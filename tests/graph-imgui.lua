-- Mod windows (a11y-graph-imgui): a fake IMGUI tree shaped like Trials of Tav's window.
local root = assert(arg[1])
local Imgui = assert(loadfile(root .. "/lua/a11y-graph-imgui.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local serial = 0
local calls = {}
local function element(kind, props, kids)
    serial = serial + 1
    local o = { Type = kind, Handle = kind .. "#" .. serial, Visible = true, Children = kids or {} }
    for k, v in pairs(props or {}) do o[k] = v end
    for _, child in ipairs(o.Children) do child.ParentElement = o end
    return o
end
local function handler(name) return function(self, value) calls[#calls + 1] = { name = name, self = self, value = value } end end

local start = element("Button", { Label = "Start", OnClick = handler("start") })
local previous = element("Button", { Label = "  <  ", OnClick = handler("previous") })
local balanced = element("RadioButton", { Label = "Roguelike (Bias Balanced)", Active = false, OnChange = handler("balanced") })
local lower = element("RadioButton", { Label = "Roguelike (Bias Lower Tier)", Active = true, OnChange = handler("lower") })
local hidden = element("RadioButton", { Label = "level 5 - 7", Visible = false })
local pages = element("Group", { Label = "0000029", }, { previous, element("Text", { Label = "1/4" }),
    element("Button", { Label = "  >  ", OnClick = handler("next") }) })
local play = element("TabItem", { Label = "Play" }, {
    element("SeparatorText", { Label = "Start Menu" }),
    element("Table", { Label = "0000AB" }, { element("TableRow", {}, { element("TableCell", {}, {
        element("Text", { Label = "Scenarios" }), pages, lower, balanced, hidden }) }) }),
    element("Image", {}), start })
local box = element("Checkbox", { Label = "Hard mode##hm", Checked = false, OnChange = handler("hard") })
local combo = element("Combo", { Label = "Speed", Options = { "Slow", "Fast" }, SelectedIndex = 0, OnChange = handler("speed") })
local slider = element("SliderInt", { Label = "Teleport", Value = { 30, 0, 0, 0 }, Min = { 0, 0, 0, 0 }, Max = { 60, 0, 0, 0 },
    OnChange = handler("teleport") })
local header = element("CollapsingHeader", { Label = "Advanced", Open = false,
    SetOpen = function(self, open) self.Open = open end }, { element("Text", { Label = "Inside" }) })
local config = element("TabItem", { Label = "Config" }, { box, combo, slider, header })
local tabs = element("TabBar", { Label = "000003" }, { play, config })
local window = element("Window", { Label = "Trials of Tav v2.3.5.1", Open = true, OnClose = handler("close") },
    { element("Text", { Label = "" }), tabs })

local ui = {
    typeOf = function(o) return o.Type end,
    isImgui = function(v) return type(v) == "table" and v.Type ~= nil end,
    mods = function() return { ToT = { Tabs = tabs, Other = 5 } } end,
    translate = function(_, fallback) return fallback end,
    format = function(_, fallback, ...) return string.format(fallback, ...) end,
    log = function() end,
}
local A = Imgui.new(ui)
check(A.window(0) == window, "an open window is found from a mod's global, up its parents")

local function labels(snapshot)
    local out = {}
    for _, e in ipairs(snapshot.entries) do out[#out + 1] = e.label end
    return table.concat(out, " | ")
end
local function entry(snapshot, label)
    for _, e in ipairs(snapshot.entries) do if e.label == label then return e end end
end
local snapshot, bindings = A.inspect(window)
local said = labels(snapshot)
check(snapshot.title == "Trials of Tav v2.3.5.1", "the window's label is its title")
check(said == "Play | Config | Start Menu | Scenarios | Previous | Page 1 of 4 | Next | Roguelike (Bias Lower Tier) | Roguelike (Bias Balanced) | Start",
    "the chosen tab is read in drawing order, hidden and empty elements left out: " .. said)
check(entry(snapshot, "Play").selected and entry(snapshot, "Play").stop == "tabs", "tabs are their own stop, the chosen one selected")
check(entry(snapshot, "Start Menu").role == "String", "a separator text is a heading")
check(entry(snapshot, "Roguelike (Bias Lower Tier)").selected and not entry(snapshot, "Roguelike (Bias Balanced)").selected,
    "a radio button says whether it is chosen")

check(A.perform(bindings[entry(snapshot, "Start").key], "activate"), "Enter on a button is taken")
check(calls[#calls].name == "start" and calls[#calls].self == start, "and calls its OnClick with the element")
A.perform(bindings[entry(snapshot, "Roguelike (Bias Balanced)").key], "activate")
check(calls[#calls].name == "balanced" and calls[#calls].value == false, "a radio button's OnChange gets its Active, as a click does")
check(not A.perform(bindings[entry(snapshot, "Scenarios").key], "activate"), "text cannot be pressed")

-- Another tab.
A.perform(bindings[entry(snapshot, "Config").key], "activate")
snapshot, bindings = A.inspect(window)
said = labels(snapshot)
check(said == "Play | Config | Hard mode | Speed | Teleport | Advanced", "the chosen tab's elements replace the first's: " .. said)
check(entry(snapshot, "Config").selected, "the chosen tab is selected")
local hard = entry(snapshot, "Hard mode")
check(hard.role == "TickBox" and hard.value == false, "a checkbox says its state, its ID after ## hidden")
A.perform(bindings[hard.key], "activate")
check(box.Checked == true and calls[#calls].name == "hard" and calls[#calls].value == true, "Enter flips a checkbox and tells the mod")
local speed = entry(snapshot, "Speed")
check(speed.role == "ComboBox" and speed.value == "Slow" and speed.adjust, "a combo says its choice and is adjusted")
check(A.perform(bindings[speed.key], "adjust", 1) and combo.SelectedIndex == 1 and calls[#calls].value == 1, "Right picks the next option")
check(not A.perform(bindings[speed.key], "adjust", 1), "past the last option nothing changes")
local teleport = entry(snapshot, "Teleport")
check(teleport.value == "30", "a slider says its value")
A.perform(bindings[teleport.key], "adjust", -1)
check(slider.Value[1] == 29 and calls[#calls].name == "teleport", "Left lowers an integer slider by one")
local advanced = entry(snapshot, "Advanced")
check(advanced.expandable and not advanced.expanded, "a collapsing header is a closed group")
A.perform(bindings[advanced.key], "expand")
snapshot = A.inspect(window)
check(entry(snapshot, "Inside") and entry(snapshot, "Inside").parent == advanced.key, "opened, its contents are listed under it")

-- The window's message line.
local message = element("Text", { Label = "" })
local noted = element("Window", { Label = "Noted", Open = true }, { message, element("Button", { Label = "Reset Templates" }) })
check(A.inspect(noted).passiveSpeech == nil, "an empty message line says nothing")
message.Label = "Resetting templates..."
local n1 = A.inspect(noted)
check(n1.passiveSpeech and n1.passiveSpeech.text == "Resetting templates...", "a new message is said")
local n2 = A.inspect(noted)
check(n2.passiveSpeech.key == n1.passiveSpeech.key, "the same message keeps its key, so it is said once")
message.Label = "Resetting templates... Templates reset"
local n3 = A.inspect(noted)
check(n3.passiveSpeech.key ~= n1.passiveSpeech.key and n3.passiveSpeech.text == "Templates reset", "a grown message says what it added")
message.Label = ""
A.inspect(noted)
message.Label = "Templates reset"
local n4 = A.inspect(noted)
check(n4.passiveSpeech.key ~= n3.passiveSpeech.key and n4.passiveSpeech.text == "Templates reset", "the same words again later are said again")

-- Escape.
check(snapshot.back == "imgui/close", "Escape closes the window")
A.perform(bindings["imgui/close"], "activate")
check(window.Open == false and calls[#calls].name == "close", "closing sets Open off and calls the window's OnClose")
check(A.window(10) == nil, "a closed window is no longer offered")

-- Lists side by side in table cells: each cell's title is a heading, never the last radio's description;
-- a list of one page loses its page arrows.
local function cell(kids) return element("TableCell", {}, kids) end
local lists = element("Window", { Label = "Lists", Open = true }, { element("Table", {}, { element("TableRow", {}, {
    cell({ element("Text", { Label = "Scenarios" }), element("Group", {}, { element("Button", { Label = "<" }),
        element("Text", { Label = "1/2" }), element("Button", { Label = ">" }) }), element("RadioButton", { Label = "Rogue" }) }),
    cell({ element("Text", { Label = "Maps" }), element("Group", {}, { element("Button", { Label = "<" }),
        element("Text", { Label = "1/1" }), element("Button", { Label = ">" }) }), element("RadioButton", { Label = "Random" }) }) }) }) })
local s4 = A.inspect(lists)
said = labels(s4)
check(said == "Scenarios | Previous | Page 1 of 2 | Next | Rogue | Maps | Random", "lists in cells: " .. said)
check(entry(s4, "Maps").role == "String" and entry(s4, "Scenarios").role == "String", "a list's title is a heading")
check(entry(s4, "Rogue").reason == nil, "the next column's title is not the radio's description")
check(entry(s4, "Random").region == entry(s4, "Maps").key, "the list is its heading's zone")

-- Trials' settings: a separator, a checkbox, its description; a heading starts a zone.
local wolf = element("Checkbox", { Label = "Lone Wolf Mode", Checked = false })
local settings = element("Window", { Label = "Settings", Open = true }, {
    element("SeparatorText", { Label = "Global Settings - Host only" }),
    element("Separator", {}), element("Checkbox", { Label = "Hell Mode" }), element("Text", { Label = "An unfair challenge." }),
    element("Separator", {}), wolf, element("Text", { Label = "Rebalanced for solo players." }),
    element("Separator", {}), element("Text", { Label = "A note on its own." }) })
local s3 = A.inspect(settings)
said = labels(s3)
check(said == "Global Settings - Host only | Hell Mode | Lone Wolf Mode | A note on its own.",
    "each setting is one entry with its description; a text after a separator stays its own: " .. said)
check(entry(s3, "Lone Wolf Mode").reason == "Rebalanced for solo players.", "the description is the setting's")
check(entry(s3, "Lone Wolf Mode").region == entry(s3, "Global Settings - Host only").key, "entries under a heading are its zone")

-- A control with no label takes the text beside it (MCM's checkboxes and lists).
local mcmBox = element("Checkbox", { Label = "", Checked = true, OnChange = handler("mcm") })
local mcmCombo = element("Combo", { Label = "", Options = { "Default", "Big" }, SelectedIndex = 0 })
local mcm = element("Window", { Label = "Mod Configuration Menu 1.43", Open = true }, {
    element("Text", { Label = "IMGUI font" }), mcmCombo, element("Text", { Label = "Set the IMGUI font." }),
    mcmBox, element("Text", { Label = "Apply font style to all mods", SameLine = true }) })
window.Open = true
local two = Imgui.new({ typeOf = ui.typeOf, isImgui = ui.isImgui, windows = function() return { window, mcm } end,
    mods = ui.mods, translate = ui.translate, format = ui.format, log = ui.log, now = function() return 0 end })
local s2 = two.inspect(mcm)
said = labels(s2)
check(said == "IMGUI font | Apply font style to all mods",
    "unlabeled controls are named by the text beside them: " .. said)
check(entry(s2, "IMGUI font").reason == "Set the IMGUI font.", "and the line after a control is said with it, as its description")
check(entry(s2, "IMGUI font").role == "ComboBox" and entry(s2, "Apply font style to all mods").role == "TickBox",
    "the named entries are the controls themselves")
check(s2.switchKey == "imgui/switch", "with two windows open, Ctrl+Tab is offered")
local first = two.window(0)
local _, b2 = two.inspect(first)
check(two.perform(b2["imgui/switch"], "activate") and two.window(0) ~= first, "Ctrl+Tab goes to the other window")
two.perform(b2["imgui/switch"], "activate")
check(two.window(0) == first, "and round again")

-- The extender's own list, when it has one.
window.Open = true
local listed = Imgui.new({ typeOf = ui.typeOf, isImgui = ui.isImgui, windows = function() return { window } end,
    mods = function() error("not scanned") end, translate = ui.translate, format = ui.format, log = ui.log })
check(listed.window(0) == window, "Ext.IMGUI.GetWindows is used when the extender has it")

print("Mod windows: " .. checks .. " IMGUI reader checks passed")
