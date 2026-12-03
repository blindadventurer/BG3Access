-- Following the game's popups on the pad: the reaction prompt (ReactionDecisionPopup_c), the
-- quick menu (ShortcutsMenu_c, x:Name shortcutsMenu, ContextName GameMenu) and the spell
-- variants fly-out (SelectionFlyOut_c). The trees use the names in the game's XAML. On a
-- followed screen the graph must never press, focus, scroll or take a key.
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
ReactionGraph = assert(loadfile(root .. "/lua/a11y-graph-reaction.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local loca = {}
local now, published, queue, spoken = 0, nil, {}, {}
local driven = {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return loca[handle] or handle end } }
Lang = { t = function(key, fallback) return fallback or key end,
    f = function(_, fallback, ...) return string.format(fallback, ...) end }
Pad = { HUD_WIDGETS = { HotBar = true, PartyLine_c = true },
    PROMPT_BUTTON = { UIAccept = "A", UICancel = "B", UIMessageBoxX = "X", UIMessageBoxY = "Y" } }
local canvas = node("Canvas")
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "a prompt's input-event Content is never read")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return false end
function Ext.Graph.CanOwnInput() return false end
for _, name in ipairs({ "FocusControl", "Activate", "ScrollItemIntoView", "SetControlValue", "ClickControl",
    "SelectTab", "PressControl", "OpenContextMenu" }) do
    Ext.Graph[name] = function(o) driven[#driven + 1] = { name = name, object = o }; return true end
end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log(s) error(s) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
local tickFn
function Host.subscribe(fn) tickFn = fn; return 1 end
function Host.unsubscribe() tickFn = nil end
GraphHost, GraphCore = Host, K
local function tick() now = now + 100; tickFn() end
local function last() return spoken[#spoken] and spoken[#spoken].text or "" end
local function has(s, word) return s ~= nil and s:find(word, 1, true) ~= nil end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function quiet() return published == nil and #driven == 0 end
local function prompt(name, tag, event, extra)
    local props = { Name = name, Tag = tag, BoundEvent = event }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.LSButton", props)
end
local function fresh() spoken, driven = {}, {} end
-- The controller HUD stays up under every popup; its portraits are buttons.
local partyLine = node("ls.UIWidget", { Name = "PartyLine_c", ContextName = "PartyLine" }, { prompt("Portrait") })

-- ReactionDecisionPopup_c: the game's cursor walks the reactions and the spell being cast.
local shadowheart = node("ls.Character", { Name = "Shadowheart" })
local shieldDc = node("ls.VMInterruptDecision", { Id = "Shield", Enabled = true, Decision = "Ask" })
local rebukeDc = node("ls.VMInterruptDecision", { Id = "Rebuke", Enabled = true, Decision = "Ask" })
local shield = node("ls.LSButton", { Name = "FocusableContent", DataContext = shieldDc },
    { text("Shield", "Name"), text("Cost:", "CostTxt"), text("Free", "CostFreeTxt") })
local rebuke = node("ls.LSButton", { Name = "FocusableContent", DataContext = rebukeDc }, { text("Hellish Rebuke", "Name") })
local person = node("StackPanel", { Name = "InterruptorRoot", DataContext = node("ls.VMInterruptor", { Character = shadowheart }) },
    { node("StackPanel", { Name = "InterruptorList" }, { node("ItemsControl", {}, { shield, rebuke }) }) })
local sourceSpell = node("ls.LSNineSliceImage", { Name = "SourceSpell" }, { text("Fire Bolt", "Name") })
local eventRoot = node("StackPanel", { Name = "EventRoot" }, {
    text("Reaction"), text("Imp casts Fire Bolt at Shadowheart.", "ReactionTypeText"), sourceSpell,
    text("Choose a reaction.", "ReactionCTAText"),
    node("ScrollViewer", {}, { node("StackPanel", {}, { node("ContentPresenter", { Name = "MainPlayer" }, { person }) }) }) })
local selectBtn = prompt("SelectBtn", "Select", "UIAccept")
local confirmBtn = prompt("ConfirmReactionsBtn", "Confirm selection", "UITakeAll", { IsEnabled = false })
local prompts = node("StackPanel", { Name = "ButtonPrompts" }, { selectBtn, confirmBtn,
    prompt("ToggleTooltips", "Tooltips (off)", "UIShowInfo"), prompt("SkipReactionsBtn", "Skip all", "UICancel") })
local reactionRoot = node("Grid", { Name = "Root", Visibility = "Collapsed" }, {
    node("StackPanel", { Name = "WaitingSpinner", Visibility = "Collapsed" }, { text("", "WaitPlayerLabel") }),
    node("Grid", { Name = "ReactionPanel" }, { node("DockPanel", { Name = "SideDock" }, {
        node("ItemsControl", { Name = "EventsList" }, { node("ContentPresenter", {}, { eventRoot }) }) }), prompts }) })
local reactionPad = node("ls.UIWidget", { Name = "ReactionDecisionPopup_c", ContextName = "ReactionDecision" }, { reactionRoot })
canvas.children = { partyLine, reactionPad }
check(Host.snapshot() == nil, "a hidden controller reaction prompt claims nothing")
reactionRoot.props.Visibility = "Visible"
reactionPad.props.FocusedElement = shield
local s = assert(Host.snapshot())
check(s.follow and s.key == "Reaction" and s.modal and s.title == "Choose a reaction.",
    "the pad's reaction prompt is followed over the HUD, titled by the game")
check(s.focusKey == "react/1/1/Shield", "the game's focus is on its first reaction: " .. tostring(s.focusKey))
check(entry(s, "react/1/1/Shield").label == "Shadowheart: Shield" and entry(s, "react/1/1/Shield").value == "Cost:, Free",
    "a reaction names who reacts, with what, and its cost")
check(entry(s, "event/1/spell").label == "Fire Bolt", "the spell being reacted to is a place of its own")
check(entry(s, "button/ConfirmReactionsBtn").value == "Y" and entry(s, "button/ConfirmReactionsBtn").enabled == false
    and entry(s, "button/SkipReactionsBtn").value == "B" and entry(s, "button/SelectBtn").value == "A",
    "the prompts carry the pad's buttons")
check(not entry(s, "react/1/1/Shield").activate and not entry(s, "button/SkipReactionsBtn").activate,
    "nothing on the pad's prompt is the graph's to press")
fresh(); Nav.start(); tick()
check(has(last(), "Choose a reaction.") and has(last(), "Shadowheart: Shield"), "opening says the prompt and the reaction: " .. last())
reactionPad.props.FocusedElement = rebuke; tick()
check(has(last(), "Hellish Rebuke") and not has(last(), "Choose a reaction."), "the game's next reaction is said alone: " .. last())
reactionPad.props.FocusedElement = sourceSpell; tick()
check(has(last(), "Fire Bolt"), "the focus on the source spell names it")
-- A choice is the game's: Decision Use; the confirm prompt comes alive. The prompt is not said again.
reactionPad.props.FocusedElement = shield; tick()
local before = #spoken
shieldDc.props.Decision = "Use"; confirmBtn.props.IsEnabled = true; tick()
check(#spoken == before + 1 and has(last(), "selected") and not has(last(), "Choose a reaction."),
    "choosing says the state only: " .. last())
check(quiet(), "no key taken, nothing pressed")
Nav.stop()
reactionRoot.props.Visibility = "Collapsed"
check(Host.snapshot() == nil, "answered, the prompt is gone")

print("graph-follow-popups: " .. checks .. " checks passed")
