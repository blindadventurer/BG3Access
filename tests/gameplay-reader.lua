local root = assert(arg[1])
_P = function() end
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local subscriptions, nextId, spoken, now = {}, 0, {}, 0
local function event(name)
    subscriptions[name] = {}
    return {
        Subscribe = function(_, fn) nextId = nextId + 1; subscriptions[name][nextId] = fn; return nextId end,
        Unsubscribe = function(_, id) subscriptions[name][id] = nil end,
    }
end
local function fire(name, value)
    for _, fn in pairs(subscriptions[name]) do fn(value) end
end
local function node(kind, props, children)
    return { Type = kind, props = props or {}, children = children or {} }
end
local canvas = node("Canvas")
Ext = {
    Events = { Tick = event("Tick"), KeyInput = event("KeyInput"),
        ControllerButtonInput = event("ControllerButtonInput"), ControllerAxisInput = event("ControllerAxisInput") },
    Utils = { MonotonicTime = function() return now end, MicrosecTime = function() return now * 1000 end },
    ClientUI = { GetRoot = function() return canvas end },
}
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
A11y.say = function(text) spoken[#spoken + 1] = text end
A11y.props = function(object) assert(not object.forbidden, "generic reader descended into unsupported UI"); return object.props end
A11y.realType = function(object) return object.Type end
A11y.splitToString = function(kind) return kind, "" end
A11y.kids = function(object) return object.children, #object.children end
local Pad = assert(loadfile(root .. "/lua/a11y-pad.lua"))()
local graphOwns, playing = false, false
GraphUI = { owns = function() return graphOwns end }
local calls = { walk = 0, combat = 0, step = 0, stop = 0, scan = 0 }
Nav = {
    me = function() return playing and {} or nil end,
    listen = function() end,
    walkTick = function() calls.walk = calls.walk + 1 end,
    scanTick = function() calls.scan = calls.scan + 1; return true end,
    combatTick = function() calls.combat = calls.combat + 1 end,
    step = function() calls.step = calls.step + 1 end,
    stop = function() calls.stop = calls.stop + 1 end,
    stopArmed = function() return true end,
    walking = true,
}
Pad.accessibleTip = function() return {}, nil end
for _, name in ipairs({ "subtitleTick", "campTick", "radialTick", "ccStepTick" }) do Pad[name] = function() return nil end end
Pad.start()
local function tick(count)
    for _ = 1, count or 1 do now = now + 16; fire("Tick") end
end
local function key(name)
    local prevented = false
    local e = { Key = name, Pressed = true, PreventAction = function() prevented = true end }
    fire("KeyInput", e)
    return prevented
end
local trap = node("TextBlock", { Text = "Unrelated control", IsKeyboardFocused = true })
trap.forbidden = true
local unknown = node("ls.UIWidget", { ContextName = "UnrelatedMenu", IsVisible = true }, { trap })
canvas.children = { unknown }
tick(40)
check(#spoken == 0 and not Pad.readerInput, "unsupported UI is silent and skips all legacy readers")
check(Pad.active() == nil, "review does not scan an arbitrary screen")
check(not key("PAGEDOWN") and not key("RETURN"), "unknown screens keep both review and ordinary keys")
for _, name in ipairs({ "MainMenu_c", "GameOptions", "KeybindingOptions", "SplashScreen", "LoadingScreen" }) do
    unknown.props.ContextName = name; tick()
    check(not Pad.readerInput and Pad.active() == nil, name .. " never reactivates generic UI reading")
end
playing = true
unknown.props.ContextName = "UnrelatedMenu"
tick(15)
check(calls.walk == 0 and not key("PAGEDOWN"), "an unsupported in-session screen blocks world shortcuts behind it")
local hud = node("ls.UIWidget", { Name = "Overlay_c", IsVisible = true })
canvas.children = { hud }
tick(60)
check(calls.walk > 0 and calls.combat > 0 and Pad.readerInput, "world navigation and combat ticks remain active on HUD")
check(calls.scan == 0, "the world list is not swept in the background while none of its commands is used")
local roots, getRoot = 0, Ext.ClientUI.GetRoot
Ext.ClientUI.GetRoot = function() roots = roots + 1; return getRoot() end
tick(Pad.period)
Ext.ClientUI.GetRoot = getRoot
check(roots == 1, "the widget list is walked once a pass, not on every frame: " .. roots)
check(key("PAGEDOWN"), "world scanner still owns its mapped key")
tick()
check(calls.step == 1, "world review command reaches navigation helper")
tick(60)
check(calls.scan > 0, "while its commands are in use the world list is kept fresh")
check(not key("RETURN") and not key("A"), "ordinary keyboard keys are not suppressed to force controller UI")
local container = node("ls.UIWidget", { Name = "Container_c", ContextName = "Container", IsVisible = true })
canvas.children = { hud, container }
local walked, said = calls.walk, #spoken
tick(30)
check(calls.walk == walked and #spoken == said and not Pad.readerInput,
    "an open container suspends world navigation, and the old reader leaves it to the graph")
local dialogueWidget = node("ls.UIWidget", { Name = "Dialogue_c", IsVisible = true })
canvas.children = { hud, dialogueWidget }
local heard = #spoken
tick(15)
check(#spoken == heard and not Pad.readerInput, "the old reader reads no conversation: the graph does")
graphOwns = true
tick()
check(not Pad.readerInput and not key("PAGEDOWN"), "graph ownership releases legacy shortcuts")
graphOwns = false
canvas.children = { hud }; tick()
key("PAGEDOWN")
canvas.children = { hud, unknown }; tick()
check(calls.step == 1 and #Pad.queue == 0, "screen transition discards queued world commands")
fire("ControllerAxisInput", { Axis = "LeftX", Value = 1 })
tick()
check(calls.stop == 1, "stick still cancels an ordered walk while an unsupported screen is open")
Pad.stop()
check(next(subscriptions.Tick) == nil and next(subscriptions.KeyInput) == nil, "stopping removes gameplay subscriptions")
print(string.format("%d gameplay reader checks passed", checks))
