-- Keeping the controller interface up while the keyboard is touched.
--
-- The layer is a controller-only reader that has to press keyboard keys, and BG3's Input Mode
-- is "Auto" by default, which means "follow whatever device was used last". So a keystroke
-- flips the interface to mouse-and-keyboard, the `_c` widgets are torn down and rebuilt, and
-- whatever the player was doing - a name half typed into a box - goes with them. Setting Input
-- Mode to Controller in the options fixes it and does not survive a restart.
--
-- What is already known, and it is all negative (`experiment-results.md` §D9, §E8):
--
--   * `GlobalSwitches.ControllerMode` is **read-only**: "Cannot set property
--     GlobalSwitches::ControllerMode - property is read-only", while the boolean switches
--     beside it write fine.
--   * Driving the options combo box - `SelectedIndex`, `SelectedItem`, `IsSelected` on the
--     item - moves the *widget* and leaves the setting alone. All three return ok. This is the
--     third case in this engine of a successful return meaning nothing.
--   * The setting is not saved anywhere: set it, restart, it is back to Auto.
--   * Real mouse clicks through the options screen do apply it (`tools/set-input-mode.ps1`),
--     which is the only route that has ever worked and needs the options screen and a
--     measured screen position.
--
-- This probe is four things nobody has tried, each of which would settle it on its own, plus
-- the measurement that says whether the cheapest fix of all is already sitting there.
--
-- ## 1. `MO.watch()` - does suppressing a key stop the flip?
--
-- The layer already calls `PreventAction()` on its own five keys. If a suppressed key does
-- not flip the mode and an ordinary letter does, then the answer to the whole problem is
-- "suppress everything", and it is a five-line change.
--
-- Nobody can tell from inside the game today, because `watchMode` waits `UI_GRACE = 3` misses
-- before it says a word - about a second and a half - specifically so that one screen
-- replacing another does not announce itself. A flip that lasts a few frames is invisible
-- underneath that, and "returns *shortly* into keyboard mode" is exactly a flip that lasts a
-- few frames. So this watches the same question with no grace at all and no speech, logging
-- every transition with the tick it happened on and the key that was pressed just before it.
--
-- ## 2. `MO.flags()` - the client's own ControllerMode bit
--
-- `EclCharacter.InputController` is an `EclInputController`, and it carries
-- `Flags: ClientInputControllerFlags`, an enum whose only member is `ControllerMode`. That is
-- a per-client flag with the right name on the right object, and §D9 never saw it - it went
-- straight from `GlobalSwitches` to the options widget. It may be a report rather than a
-- control. It is one write to find out.
--
-- ## 3. `MO.model()` - write the setting where the binding is listening
--
-- §D9 wrote the *widget*: `combo:SetProperty("SelectedIndex", n)`. A WPF-style binding does
-- not carry a direct dependency-property write back to its source, which is exactly why the
-- widget moved and the setting did not. What a binding does listen to is its **source** - the
-- view model behind the row - and the Script Extender's own documentation shows viewmodel
-- properties participating in binding in both directions.
--
-- Needs the options screen open, so it is a function to call rather than something the watcher
-- does. It dumps the row's DataContext first and writes second, and it reports
-- `GlobalSwitches.ControllerMode` before and after, because that is the only thing that counts.
--
-- ## 4. `MO.inject()` - make the pad the last device touched
--
-- This one does not need the setting at all, and if it works it is better than the setting,
-- because it survives a restart and needs no options screen. Auto follows the last device, so
-- if a controller input arrives right after each keystroke, Auto's answer is "controller".
--
-- §C5 tried `DeviceEventInjects` and the focus did not move, and reasoned that the entry
-- carries no value where a real input does. `InputManager.InputInjects` is the one that does:
-- the IDE helpers describe `InputInjectInputData` as an `InputInputRawChange` with
-- `Input {DeviceId, InputId}`, `Value {State, Value, Value2}` and `InjectRawInput` - a raw
-- input on a named device, which is the layer the "last device" question is answered at.
-- §C5 called this structure opaque and moved on; it is not opaque any more.
--
-- Moving focus is not the goal here and would be a nuisance. A stick axis at zero is the
-- gentlest thing that is still an input.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-mode", "MO")
--     Mods.BG3Access.MO.state()      -- everything, to A11y/mode_state.json
--     Mods.BG3Access.MO.watch()      -- start the no-grace transition log
--     Mods.BG3Access.MO.flags()      -- try lever 2
--     Mods.BG3Access.MO.inject()     -- try lever 4
--     Mods.BG3Access.MO.model()      -- try lever 3, with the options screen open
--     Mods.BG3Access.MO.stop()
--
-- Every one of them writes its result to a JSON file rather than the console: the console
-- renders non-Latin text as question marks and a busy screen pushes it out of the buffer
-- within a second (§E7).

local A, Pad = _G.A11y, _G.Pad
if A == nil or Pad == nil then
    Ext.Utils.Print("[mode] the layer is not up - push it first")
    return
end

local M = { ticks = 0, log = {}, lastUp = nil, lastKey = nil, lastKeyTick = -1 }

local function soft(fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    return nil
end

local function str(v) return tostring(soft(function() return tostring(v) end)) end

local function mode()
    return str(soft(function() return Ext.Utils.GetGlobalSwitches().ControllerMode end))
end

--- Are the controller screens up? The same test `a11y-pad` uses, without its grace period.
local function uiUp()
    local ws = soft(Pad.findWidgets) or {}
    if #ws == 0 then return nil end
    for i = 1, #ws do
        local w = ws[i]
        if w.visible ~= false and type(w.name) == "string" and w.name:sub(-2) == "_c" then
            return true
        end
    end
    return false
end

--- The client character's own input controller, which is where the per-client ControllerMode
--- flag lives. Reached the way the layer reaches anything about the played character.
local function inputController()
    local me = soft(function() return Ext.Entity.GetLocalPlayer() end)
    if me == nil and _G.Nav ~= nil then me = soft(_G.Nav.me) end
    if me == nil then return nil, "no local player" end
    -- `EclCharacter` is a component and the entity exposes it as `ClientCharacter`, not as
    -- `Character` - which is the server-side one and comes back nil on the client. The first
    -- run of this probe asked for the wrong name and reported "no InputController", which is
    -- a different thing from "the field is not there".
    local ch = soft(function() return me.ClientCharacter end)
    if ch == nil then ch = soft(function() return me.Character end) end
    if ch == nil then return nil, "no ClientCharacter component on the local player" end
    local ic = soft(function() return ch.InputController end)
    if ic == nil then return nil, "no InputController on the client character" end
    return ic
end

local function dump(o, depth)
    depth = depth or 0
    local p = soft(function() return o:GetAllProperties() end)
    if type(p) ~= "table" then
        -- Not a Noesis object. A plain SE struct is read by pairs().
        local out = {}
        local ok = pcall(function()
            for k, v in pairs(o) do
                local t = type(v)
                out[tostring(k)] = (t == "userdata" or t == "table")
                                   and (t .. ": " .. str(v)) or str(v)
            end
        end)
        if not ok then return str(o) end
        return out
    end
    local out = {}
    for k, v in pairs(p) do out[tostring(k)] = str(v) end
    return out
end

--- Everything about the input state right now, in one file.
function M.state(tag)
    local im = soft(Ext.ClientInput.GetInputManager)
    local ic, icErr = inputController()
    local out = {
        tag = tag or "state",
        controllerMode = mode(),
        controllerUiUp = str(uiUp()),
        inputManager = (im ~= nil) and {
            allowKeyboardMouse = str(soft(function() return im.ControllerAllowKeyboardMouseInput end)),
            allowDeviceEvents = str(soft(function() return im.AllowDeviceEvents end)),
            playerDeviceIDs = dump(soft(function() return im.PlayerDeviceIDs end)),
            playerDevices = dump(soft(function() return im.PlayerDevices end)),
        } or "no input manager",
        inputController = (ic ~= nil) and dump(ic) or ("nil: " .. tostring(icErr)),
    }

    -- Every device the game knows, so the injection below has a real id to aim at rather
    -- than the 1 and 3 that §C5 happened to see.
    if im ~= nil then
        local devs = {}
        soft(function()
            local pd = im.PerDeviceData
            for i = 1, #pd do devs[#devs + 1] = dump(pd[i]) end
        end)
        out.devices = devs
    end

    A.write("mode_state", out)
    Ext.Utils.Print("[mode] ControllerMode=" .. out.controllerMode ..
                    " uiUp=" .. out.controllerUiUp ..
                    " -> A11y/mode_state.json")
    return out
end

-- 1. The no-grace watcher -------------------------------------------------------------

local function note(what)
    M.log[#M.log + 1] = { tick = M.ticks, at = str(soft(Ext.Utils.MonotonicTime)),
                          what = what, mode = mode(),
                          sinceKey = (M.lastKeyTick >= 0) and (M.ticks - M.lastKeyTick) or -1,
                          lastKey = M.lastKey }
    A.write("mode_log", M.log)
end

local function onKey(e)
    if soft(function() return e.Pressed end) ~= true then return end
    M.lastKey = str(soft(function() return tostring(e.Key) end))
    M.lastKeyTick = M.ticks
    -- Deliberately not prevented. The layer's own handler is still subscribed and still
    -- suppresses its five; everything else reaches the game exactly as it normally would,
    -- which is the behaviour being measured.
    note("key " .. tostring(M.lastKey))
end

local function tick()
    M.ticks = M.ticks + 1
    local up = uiUp()
    if up ~= nil and up ~= M.lastUp then
        local was = M.lastUp
        M.lastUp = up
        if was ~= nil then note(up and "UI BACK UP" or "UI WENT DOWN") end
    end
end

--- Log every flip at full rate, with the key that preceded it.
---
--- `sinceKey` in the log is the number of frames between the last keypress and the flip. A
--- suppressed key that never flips the mode will show a keypress with no flip after it; an
--- ordinary letter that does will show "UI WENT DOWN" one or two frames later, and then
--- "UI BACK UP" when the pad is next touched. That comparison is the whole experiment.
function M.watch()
    M.stop()
    M.ticks, M.log, M.lastUp, M.lastKey, M.lastKeyTick = 0, {}, uiUp(), nil, -1
    M.tickId = Ext.Events.Tick:Subscribe(tick)
    M.keyId = Ext.Events.KeyInput:Subscribe(onKey)
    _G.A11Y_MODE = { tick = M.tickId, key = M.keyId }
    note("watch started")
    Ext.Utils.Print("[mode] watching, uiUp=" .. str(M.lastUp) ..
                    " - press the layer's keys and then ordinary letters, " ..
                    "then read A11y/mode_log.json")
    return true
end

function M.stop()
    local ids = _G.A11Y_MODE
    if ids ~= nil then
        if ids.tick ~= nil then soft(function() Ext.Events.Tick:Unsubscribe(ids.tick) end) end
        if ids.key ~= nil then soft(function() Ext.Events.KeyInput:Unsubscribe(ids.key) end) end
    end
    M.tickId, M.keyId, _G.A11Y_MODE = nil, nil, nil
    return true
end

-- 2. The client's own flag ------------------------------------------------------------

--- Try to put `ControllerMode` into the client input controller's flags.
---
--- Written both ways round, because a flags field in this binding is sometimes a string,
--- sometimes a table of set members, and guessing wrong throws rather than returning nil.
--- Every attempt is recorded with what `GlobalSwitches.ControllerMode` and the live interface
--- did afterwards, which is the only evidence that counts (§D9's normative rule).
function M.flags()
    local ic, err = inputController()
    if ic == nil then
        Ext.Utils.Print("[mode] flags: " .. tostring(err))
        return nil
    end
    local before = { flags = str(soft(function() return ic.Flags end)),
                     mode = mode(), uiUp = str(uiUp()) }
    local attempts = {}
    local forms = {
        { "Flags = \"ControllerMode\"", function() ic.Flags = "ControllerMode" end },
        { "Flags = {ControllerMode}", function() ic.Flags = { "ControllerMode" } end },
        { "Flags = 1", function() ic.Flags = 1 end },
        { "Active = true", function() ic.Active = true end },
    }
    for _, f in ipairs(forms) do
        local ok, e = pcall(f[2])
        attempts[#attempts + 1] = { form = f[1], ok = ok, err = ok and nil or tostring(e),
                                    flags = str(soft(function() return ic.Flags end)),
                                    mode = mode(), uiUp = str(uiUp()) }
    end
    local out = { before = before, attempts = attempts }
    A.write("mode_flags", out)
    for _, a in ipairs(attempts) do
        Ext.Utils.Print("[mode] " .. a.form .. " ok=" .. tostring(a.ok) ..
                        " flags=" .. a.flags .. " mode=" .. a.mode .. " ui=" .. a.uiUp)
    end
    return out
end

-- 5. Which device the game thinks the player is holding ---------------------------------
--
-- Found by the first run of `state()` rather than by reading anything, and it is the most
-- promising thing in the whole file:
--
--     PerDeviceData   DeviceId 0  ControllerMapping 0   InputPlayerIndex -1     the keyboard
--                     DeviceId 1  ControllerMapping 1   InputPlayerIndex -1     the mouse
--                     DeviceId 3  ControllerMapping 2   InputPlayerIndex  0     the pad
--     PlayerDevices   { 0, -1, -1, -1 }
--
-- The pad is present and already assigned to player 0. `PlayerDevices[1]` - player one - says
-- **0**, the keyboard, and it said that at a moment when the interface was in mouse mode. That
-- is what "Auto" means, stored in one integer: not a setting, a record of which device the
-- player is currently driving with.
--
-- If it is writable and the game reads it rather than only writing it, then putting 3 there is
-- the whole fix - and a far better fix than the Input Mode setting, because it needs no
-- options screen, no mouse coordinates, and it can be re-asserted from the key handler on the
-- frame a key is pressed. The setting resets on restart; this can simply be held.
--
-- Reversible in one call: `MO.device(0)` puts it back.
function M.device(id)
    local im = soft(Ext.ClientInput.GetInputManager)
    if im == nil then Ext.Utils.Print("[mode] no input manager") return nil end
    local out = { before = { devices = dump(soft(function() return im.PlayerDevices end)),
                             mode = mode(), uiUp = str(uiUp()) } }
    local want = tonumber(id)
    if want == nil then
        A.write("mode_device", out)
        Ext.Utils.Print("[mode] PlayerDevices[1]=" ..
                        str(soft(function() return im.PlayerDevices[1] end)) ..
                        " uiUp=" .. out.before.uiUp)
        return out
    end
    local ok, err = pcall(function() im.PlayerDevices[1] = want end)
    out.wrote = { want = want, ok = ok, err = ok and nil or tostring(err) }
    out.after = { devices = dump(soft(function() return im.PlayerDevices end)),
                  mode = mode(), uiUp = str(uiUp()) }
    A.write("mode_device", out)
    Ext.Utils.Print("[mode] PlayerDevices[1] -> " .. want .. " ok=" .. tostring(ok) ..
                    " now=" .. str(soft(function() return im.PlayerDevices[1] end)) ..
                    " uiUp " .. out.before.uiUp .. " -> " .. out.after.uiUp)
    return out
end

--- The interface does not repaint in the same frame the field is written, so ask again.
function M.deviceResult()
    local im = soft(Ext.ClientInput.GetInputManager)
    local out = { devices = (im ~= nil) and dump(soft(function() return im.PlayerDevices end)) or "?",
                  mode = mode(), uiUp = str(uiUp()) }
    A.write("mode_device_after", out)
    Ext.Utils.Print("[mode] now: uiUp=" .. out.uiUp .. " mode=" .. out.mode)
    return out
end

-- 4. Make the pad the last device touched ---------------------------------------------

M.PAD_DEVICE = 3        -- what §E3's binding table calls the pad; `state()` confirms it live

--- Append a raw controller input and see whether the interface comes back.
---
--- The gentlest thing that is still an input: a stick axis reporting zero. It moves nothing
--- and selects nothing, and if Auto counts it as "a controller was used" then the flip a
--- keystroke causes can be undone in the same frame it happens.
---
--- `AllowDeviceEvents` is the gate §C5 found: with it false the queue fills and is never
--- drained. Set here rather than assumed, and put back afterwards is deliberately *not* done -
--- if this works, the layer wants it on permanently.
function M.inject(deviceId, inputId)
    local im = soft(Ext.ClientInput.GetInputManager)
    if im == nil then Ext.Utils.Print("[mode] no input manager") return nil end
    deviceId = tonumber(deviceId) or M.PAD_DEVICE
    inputId = inputId or "controller_axis_leftx"

    local before = { mode = mode(), uiUp = str(uiUp()),
                     allowDeviceEvents = str(soft(function() return im.AllowDeviceEvents end)) }
    soft(function() im.AllowDeviceEvents = true end)

    local attempts = {}
    local function try(name, fn)
        local ok, e = pcall(fn)
        attempts[#attempts + 1] = { form = name, ok = ok, err = ok and nil or tostring(e) }
    end

    try("InputInjects append (raw, value 0)", function()
        local q = im.InputInjects
        q[#q + 1] = { InjectRawInput = true, Debug = false,
                      Input = { DeviceId = deviceId, InputId = inputId },
                      Value = { State = "Released", Value = 0.0, Value2 = 0.0 } }
    end)
    try("DeviceEventInjects append", function()
        local q = im.DeviceEventInjects
        q[#q + 1] = { DeviceId = deviceId, EventId = 244 }   -- UIRight, harmless on a screen
    end)

    -- Read after a beat rather than immediately: the engine drains these queues on its own
    -- schedule, and §C5 measured two seconds for the device queue to empty.
    M.pending = { before = before, attempts = attempts, deviceId = deviceId, inputId = inputId }
    M.pendingAt = M.ticks
    A.write("mode_inject", M.pending)
    Ext.Utils.Print("[mode] injected on device " .. deviceId ..
                    " - call MO.injectResult() in a second or two")
    return M.pending
end

function M.injectResult()
    if M.pending == nil then Ext.Utils.Print("[mode] nothing injected yet") return nil end
    M.pending.after = { mode = mode(), uiUp = str(uiUp()) }
    A.write("mode_inject", M.pending)
    Ext.Utils.Print("[mode] before ui=" .. M.pending.before.uiUp ..
                    " mode=" .. M.pending.before.mode ..
                    " | after ui=" .. M.pending.after.uiUp ..
                    " mode=" .. M.pending.after.mode)
    return M.pending
end

-- 3. Write the setting where the binding is listening -----------------------------------

--- With the options screen open: dump the Input Mode row's model and write to it.
---
--- `Pad.findRow` already finds the row and the combo by the game's own localisation handle,
--- so this borrows it rather than matching the caption - the layer learnt that lesson once
--- already and it cost every non-Russian copy of the game.
function M.model()
    local row, err = soft(function() return Pad.findRow(Pad.schemeRow()) end)
    if row == nil then
        Ext.Utils.Print("[mode] model: " .. tostring(err) ..
                        " - is the options screen open?")
        return nil
    end
    local out = { row = row.text, mode = mode(), items = {}, attempts = {} }

    -- The model behind the row, which is the thing §D9 never looked at.
    local ctx = soft(function() return row.node:GetProperty("DataContext") end)
    out.rowContext = (ctx ~= nil) and dump(ctx) or "no DataContext on the row"
    local comboCtx = (row.combo ~= nil)
                     and soft(function() return row.combo:GetProperty("DataContext") end) or nil
    out.comboContext = (comboCtx ~= nil) and dump(comboCtx) or "no DataContext on the combo"

    local want = Pad.schemeWanted()
    local target = nil
    for i, it in ipairs(row.items) do
        out.items[i] = tostring(it.text) .. (it.selected == true and " *" or "")
        if it.text == want then target = it end
    end
    if target == nil then
        A.write("mode_model", out)
        Ext.Utils.Print("[mode] model: no '" .. tostring(want) .. "' among the items")
        return out
    end

    local function try(name, fn)
        local ok, e = pcall(fn)
        out.attempts[#out.attempts + 1] = {
            form = name, ok = ok, err = ok and nil or tostring(e),
            mode = mode(), uiUp = str(uiUp()),
        }
    end
    if comboCtx ~= nil then
        try("comboContext.Value = index", function()
            comboCtx:SetProperty("Value", target.index - 1)
        end)
        try("comboContext.SelectedIndex = index", function()
            comboCtx:SetProperty("SelectedIndex", target.index - 1)
        end)
    end
    if ctx ~= nil then
        try("rowContext.Value = index", function()
            ctx:SetProperty("Value", target.index - 1)
        end)
    end

    A.write("mode_model", out)
    for _, a in ipairs(out.attempts) do
        Ext.Utils.Print("[mode] " .. a.form .. " ok=" .. tostring(a.ok) ..
                        " mode=" .. a.mode)
    end
    return out
end

Ext.Utils.Print("[mode] ready: MO.state() / MO.watch() / MO.flags() / MO.inject() / " ..
                "MO.injectResult() / MO.model() / MO.stop()")
return M
