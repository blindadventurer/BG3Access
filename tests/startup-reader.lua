local root = assert(arg[1])
_P = function() end
Ext = { Utils = {} }
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
local Startup = assert(loadfile(root .. "/lua/a11y-startup.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    return { Type = kind, props = props or {}, children = children or {} }
end
local canvas = node("Canvas")
local hint1 = node("TextBlock", { Tag = 0, Text = '<LSTag Tooltip="Move">Move objects</LSTag><br>Use strength.', Opacity = 1 })
local hint2 = node("TextBlock", { Tag = 1, Text = "Second tip", Opacity = 1 })
local hints = node("ItemsControl", { Name = "LoadingHints" }, { hint1, hint2 })
local model = node("DCLoadingScreen", { VisibileHintIndex = 0 })
local loading = node("ls.UIWidget", { Name = "root", ContextName = "LoadingScreen", DataContext = model }, {
    hints, node("TextBlock", { Text = "75%" }), node("TextBlock", { Text = "Level debug name" }) })
local prompt = node("TextBlock", { Text = "Нажмите любую клавишу" })
local splashData = node("UIData", { SkipSplashScreen = false })
local splash = node("ls.UIWidget", { Name = "SplashScreen", DataContext = node("Widget", { Data = splashData }) }, {
    node("Control", { Name = "splashContent" }, { prompt }) })
local subscriptions = {}
local now, spoken, logs = 0, {}, {}
Ext.Graph = setmetatable({
    GetRoot = function() return canvas end,
    Read = function(object, name) return object.props[name] ~= nil, object.props[name] end,
    Children = function(object) return object.children end,
}, { __index = function(_, key) error("Startup reader must not call native action/input API: " .. key) end })
Ext.Events = { Tick = {
    Subscribe = function(_, fn) subscriptions[#subscriptions + 1] = fn; return #subscriptions end,
    Unsubscribe = function(_, id) subscriptions[id] = false end,
} }
Ext.Utils.MonotonicTime = function() return now end
Ext.Utils.Print = function(line) logs[#logs + 1] = line end
Ext.Utils.PrintError = error
A11y.say = function(text, interrupt) spoken[#spoken + 1] = text; return #spoken end
local function tick(count)
    for _ = 1, count or 1 do
        now = now + 100
        for _, fn in pairs(subscriptions) do if fn then fn() end end
    end
end
canvas.children = { splash, loading }
check(Startup.start(), "reader subscribes without any input APIs")
check(Startup.start() and #subscriptions == 1, "starting twice does not duplicate subscriptions")
tick(3)
check(#spoken == 1 and spoken[1] == "Move objects. Use strength.", "only selected, rendered loading tip is spoken")
tick(10)
check(#spoken == 1, "unchanged tip and progress do not repeat")
local getRoot, looks = Ext.Graph.GetRoot, 0
rawset(Ext.Graph, "GetRoot", function() looks = looks + 1; return getRoot() end)
tick(20)
rawset(Ext.Graph, "GetRoot", getRoot)
check(looks <= 3, "a screen already said is looked at about once a second: " .. looks .. " looks in 2 s")
model.props.VisibileHintIndex = 1
-- A screen already said is looked at once a second (146 ms a look on the loading screen, live
-- 2026-12-13): a new tip is said within that second.
tick(13)
check(spoken[2] == "Second tip" and #spoken == 2, "new tip wins while old tip is still visible during fade")
model.props.VisibileHintIndex = nil
check(Startup.snapshot() == nil, "ambiguous crossfade without the index does not guess")
hint1.props.Opacity = 0
check(Startup.snapshot().text == "Second tip", "single visible tip remains readable without index")
hint2.props.Text = "ResStr_1234"
check(Startup.snapshot() == nil, "unresolved handles are not spoken")
hint2.props.Text = "New unfinished tip"
tick()
canvas.children = { splash }
tick(13)
check(#spoken == 3 and spoken[3] == "Нажмите любую клавишу", "ready prompt replaces pending loading text")
tick(6)
check(#spoken == 3, "splash prompt is announced once")
prompt.props.Text = "Press A to continue"
tick(13)
check(spoken[4] == "Press A to continue", "input-mode prompt follows the game's rendered text")
splashData.props.SkipSplashScreen = true
check(Startup.snapshot() == nil, "automatically skipped splash does not announce a key prompt")
splashData.props.SkipSplashScreen = false
prompt.props.Opacity = 0
check(Startup.snapshot() == nil, "hidden prompt is not ready")
canvas.children = { node("ls.UIWidget", { Name = "MainMenu" }, { node("TextBlock", { Text = "New game" }) }) }
tick(5)
check(#spoken == 4, "main menu is not narrated by the startup reader")
canvas.children = { loading }; model.props.VisibileHintIndex = 1
hint2.props.Text = "Too late"
tick()
canvas.children = {}
tick(5)
check(#spoken == 4, "closing a loading screen cancels its pending tip")
canvas.children = { splash }; prompt.props.Opacity = 1
tick(3)
check(#spoken == 5, "returning to the same splash after leaving startup announces readiness again")
Startup.stop()
canvas.children = { splash }; prompt.props.Opacity = 1
tick(5)
check(#spoken == 5 and subscriptions[1] == false, "stop unsubscribes and leaves no delayed speech")
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
Ext.Graph.IsAvailable = function() return true end
Ext.Graph.IsKeyboardMode = function() return true end
Ext.Graph.CanOwnInput = function() return true end
local main = node("ls.UIWidget", { Name = "MainMenu" })
canvas.children = { main, splash }
local screen, reason = Host.snapshot()
check(screen == nil and reason == "startup screen: SplashScreen", "menu graph yields to splash even without an ordinary button")
canvas.children = { main, loading }
screen, reason = Host.snapshot()
check(screen == nil and reason == "startup screen: LoadingScreen", "menu graph yields to the loading overlay")
-- Live SE returns a bogus boxed numeric Tag. The selected model item is still
-- authoritative, including while the outgoing and incoming tips overlap.
local item1, item2 = node("ls.LoadingHint"), node("ls.LoadingHint")
model.props.LoadingHints = { item1, item2 }
model.props.VisibileHintIndex = 1
hint1.props.DataContext, hint2.props.DataContext = item1, item2
hint1.props.Tag, hint2.props.Tag = 1624340840, 1624340940
hint1.props.Opacity, hint2.props.Opacity = 1, 1
hint1.props.Text, hint2.props.Text = "Outgoing hint", "Selected hint"
canvas.children = { loading }
check(Startup.snapshot().text == "Selected hint", "model identity selects the real tip despite corrupt boxed tags")
hint2.props.Opacity = 0
check(Startup.snapshot() == nil, "outgoing tip is not guessed when the selected model has not faded in")
hint2.props.Opacity = 1
model.props.VisibileHintIndex = -1
check(Startup.snapshot() == nil, "no selected hint never speaks an old rendered item")
model.props.VisibileHintIndex = 1
model.props.LoadingHints = { item1 }
check(Startup.snapshot() == nil, "out-of-range index waits for the matching collection")
model.props.LoadingHints = { item1, item2 }
hint2.props.Text = "ResStr_1234"
check(Startup.snapshot() == nil, "model selection still requires rendered localized text")
-- A tip with an input picture: the game's text leaves a hole where the picture stands (heard
-- live: "Verwende , um die Kamera zu drehen."). The picture's input event names it: the pad's
-- button on the controller layout, the key's Shortcut on the keyboard one.
GraphHost = Host
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
TutorialGraph = assert(loadfile(root .. "/lua/a11y-graph-tutorial.lua"))()
Pad = { PROMPT_BUTTON = { UIAccept = "A", UICancel = "B" } }
local rotate = node("ls.InputEvent", { IEventID = "CameraRotateLeft", Shortcut = "Q" })
local accept = node("ls.InputEvent", { IEventID = "UIAccept", Shortcut = "Enter" })
local function glyph(event) return node("InlineUIContainer", { Child = node("ContentControl", { DataContext = event }) }) end
hint2.props.Text = "Use , to rotate the camera."
hint2.props.Inlines = { node("Run", { Text = "Use" }), glyph(accept), node("Run", { Text = ", to rotate the camera." }) }
local data = node("UIData", { UIInputMethod = "Controller" })
model.props.Data = data
check(Startup.snapshot().text == "Use A, to rotate the camera.", "the controller tip names the pad's button in the picture's place: "
    .. tostring(Startup.snapshot().text))
data.props.UIInputMethod = "Keyboard"
hint2.props.Inlines[2] = glyph(rotate)
check(Startup.snapshot().text == "Use Q, to rotate the camera.", "the keyboard tip names the key")
hint2.props.Inlines = nil
check(Startup.snapshot().text == "Use , to rotate the camera.", "a text without pictures keeps the game's rendered Text")
-- The controller splash prompt has no Text at all, only generated runs around the A picture.
splash.props.DataContext.props.Data = node("UIData", { SkipSplashScreen = false, UIInputMethod = "Controller" })
prompt.props.Text = nil
prompt.props.Inlines = { node("Run", { Text = "Press" }), glyph(accept), node("Run", { Text = "to continue" }) }
canvas.children = { splash }
check(Startup.snapshot().text == "Press A to continue", "the controller splash prompt names its button")
print(string.format("%d startup reader checks passed", checks))
