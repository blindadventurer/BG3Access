local root = assert(arg[1])
local T = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
local Source = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
local count = 0
local function check(ok, why) count = count + 1; assert(ok, why) end
local refA = { id = "a", label = "Armour Class", target = "a" }
local refB = { id = "b", label = "Concentration", target = "b" }
local refC = { id = "c", label = "Saving Throws", target = "c" }
local page = T.page("Ability", {
    { text = "First paragraph." },
    { text = "Armour Class and Concentration.<br>Last paragraph.", refs = { refA, refB, refA } },
}, { refA, refC, refC })
check(#page.lines == 3 and #page.lines[2].refs == 2 and #page.refs == 1,
    "references stay on their paragraph; duplicates are not repeated at the bottom")
check(T.page("Empty", {}) == nil and T.page("Empty", { { text = "<b></b>" } }) == nil,
    "empty markup cannot create an unclosable page")
check(T.clean("<b>Русский</b> &amp; English<br/>next") == "Русский & English\nnext",
    "formatting keeps Unicode words, punctuation and paragraph boundaries")
check(#T.page("Values", { { text = "10" }, { text = "10" } }).lines == 2,
    "equal values in different rows remain distinct")
check(#T.page("Orphans", { { text = "One.\nTwo.", refs = { refA } } }).refs == 1,
    "a reference without a matching paragraph stays reachable")
local sentences = T.page("Unbroken", { { text = "First sentence. Armour Class is next! Last sentence?", refs = { refA } } })
check(#sentences.lines == 3 and #sentences.lines[2].refs == 1,
    "one unbroken paragraph splits into sentences while its link stays on the correct sentence")
check(#T.page("Structured", { { text = "You. Serve me.\nAnother paragraph." } }).lines == 2,
    "authored paragraph boundaries take precedence over sentence punctuation")

local said, opened, pages = {}, {}, {}
pages.a = T.page("Armour Class", { { text = "Nested Saving Throws", refs = { refC } } })
pages.b = T.page("Concentration", { { text = "Maintain focus." } })
pages.c = T.page("Saving Throws", { { text = "Final explanation." } })
local reader = T.reader(K, {
    translate = function(key, fallback) return fallback or key end,
    speak = function(s) said[#said + 1] = s end,
    open = function(target) opened[#opened + 1] = target; return pages[target] end,
})
check(reader.push(page) and reader.depth() == 1 and reader.focus() == "line/1", "reader starts at first paragraph")
reader.key("DOWN"); reader.key("SPACE")
check(reader.depth() == 2 and reader.focus() == "ref/1" and #opened == 0,
    "multiple links open a chooser without eagerly resolving their targets")
reader.key("RETURN")
check(reader.depth() == 3 and opened[1] == "a", "Enter resolves only the selected reference")
reader.key("SPACE")
check(reader.depth() == 4 and opened[2] == "c", "a child page's own references can be followed recursively")
reader.key("ESCAPE"); reader.key("ESCAPE"); reader.key("ESCAPE")
check(reader.depth() == 1 and reader.focus() == "line/2", "Back restores the exact originating paragraph")
local before = #said
reader.key("F1"); reader.key("LEFT"); reader.key("RIGHT"); reader.key("TAB")
check(#said == before and reader.focus() == "line/2", "unassigned reader keys have no side effects")
reader.key("END"); reader.key("RETURN")
check(reader.depth() == 2 and opened[#opened] == "c", "unattached references remain accessible at the end")
reader.key("SPACE")
check(said[#said] == "No tooltip" and reader.depth() == 2, "a plain line answers without opening an empty child")
reader.key("ESCAPE"); reader.key("HOME"); reader.key("SPACE")
check(said[#said] == "No tooltip", "a plain parent paragraph reports no tooltip")
reader.key("ESCAPE")
check(reader.depth() == 0 and not reader.key("ESCAPE"), "last Back releases the tooltip reader")
check(not reader.push(nil) and reader.depth() == 0, "unavailable source does not capture navigation")

-- A cycle is navigable, with a bounded stack instead of eager recursion.
pages.a = T.page("Cycle", { { text = "Armour Class", refs = { refA } } })
reader.push(pages.a)
for _ = 1, 40 do reader.key("SPACE") end
check(reader.depth() == 32 and said[#said] == "Tooltip depth limit reached", "cyclic game references are bounded")
reader.clear()
check(reader.depth() == 0, "clearing on a game context change releases every child")

-- The Noesis source keeps the complete TextBlock once, while mining its inline
-- tree separately for links. Visual/logical duplicates must not repeat speech.
local serial = 0
local function object(props, children)
    serial = serial + 1
    local id = "object:" .. serial
    return setmetatable({ props = props or {}, children = children or {} }, { __tostring = function() return id end })
end
local function text(v) return type(v) == "string" and v ~= "" and v or nil end
local source = Source.new({
    read = function(o, p) return o.props[p] end,
    text = text,
    children = function(o)
        local out, seen = {}, {}
        for _, child in ipairs(o.children) do
            if not seen[child] then seen[child] = true; out[#out + 1] = child end
        end
        return out
    end,
    visible = function(o) return o.props.IsVisible ~= false and o.props.Visibility ~= "Collapsed" end,
}, T)
local grand = object({ Text = "Saving Throws", TagTooltip = "SavingThrow",
    ToolTip = object({ Content = "Make a saving throw." }) })
local tipText = object({ Text = "Uses Saving Throws.", Inlines = { grand } })
local tip = object({ Content = "Uses Saving Throws." }, { tipText })
local span = object({ Text = "Armour Class", TagTooltip = "ArmourClass", ToolTip = tip })
local block = object({ Text = "Armour Class protects you.", Inlines = { span } }, { span })
local hidden = object({ Text = "Hidden information", Visibility = "Collapsed" })
local title = object({ Text = "Setting" })
local uiRoot = object({}, { title, block, block, hidden })
local captured = source.capture(uiRoot, "Setting")
check(#captured.lines == 1 and captured.lines[1].text == "Armour Class protects you.",
    "title, hidden branches, repeated nodes and split inline copies are omitted")
check(#captured.lines[1].refs == 1, "inline links survive taking the complete parent text")
local target = captured.lines[1].refs[1].target
block.props.Text = "[ForceUpdate]"
local suffix = object({ Text = " protects you." })
block.props.Inlines = { span, suffix }
captured = source.capture(uiRoot, "Setting")
check(captured.lines[1].text == "Armour Class protects you." and #captured.lines[1].refs == 1,
    "formatted sentinel uses the actual runs while retaining the inline link")
block.props.Inlines = { span, object({ Inlines = { object({ Text = " protects" }), object({ Text = " you." }) } }) }
check(source.capture(uiRoot, "Setting").lines[1].text == "Armour Class protects you.",
    "nested formatted spans preserve authored spacing")
block.props.Text = "Armour Class protects you."
block.props.Inlines = { span }
local child = source.follow(uiRoot, target)
check(child and #child.lines[1].refs == 1, "following a rendered child preserves its own links")
local grandchild = source.follow(uiRoot, child.lines[1].refs[1].target)
check(grandchild and grandchild.lines[1].text == "Make a saving throw.", "nested checked paths resolve from the original UI root")
span.props.Visibility = "Collapsed"
check(source.follow(uiRoot, target) == nil, "a reference hidden after opening the page is no longer followable")
span.props.Visibility = nil
span.props.TagTooltip = "DifferentTerm"
check(source.follow(uiRoot, target) == nil, "recycled inline with a different term cannot open stale details")
span.props.TagTooltip = "ArmourClass"
tip.props.Inline = grand
check(source.follow(uiRoot, target) == nil, "a shared tooltip owned by another inline is rejected")
tip.props.Inline = span
tip.props.Content = object({ Description = "Unrendered contextual card" })
tip.props.IsOpen = false
check(source.follow(uiRoot, target) == nil, "unopened contextual tooltip is not scraped as if it had current content")
tip.props.IsOpen = true
check(source.follow(uiRoot, target) ~= nil, "rendered contextual tooltip requires its matching owner and open state")
uiRoot.children[2] = object({ Text = "Armour Class protects you.", Inlines = { span } })
check(source.follow(uiRoot, target) == nil, "recreated parent nodes invalidate old paths")

-- An open card the game itself hides, bound to the row's own data, will not fill by waiting:
-- the level-up's empty spell slot (CCSpellRefTooltip collapses while Spell is null, 2026-12-03,
-- tooltip-miss-1). A card still bound to another row's data may yet change, so it waits.
local opener = Source.new({
    read = function(o, p) return o.props[p] end, text = text,
    children = function(o) return o.children end,
    visible = function(o) return o.props.IsVisible ~= false and o.props.Visibility ~= "Collapsed" end,
    openTooltip = function() return true end,
}, T)
local slotModel = object({})
local slot = object({ DataContext = slotModel }, { object({ Text = "New spell!" }) })
slot.props.ToolTip = object({ IsOpen = true, PlacementTarget = slot, Visibility = "Collapsed", DataContext = slotModel })
local page, why = opener.control(slot, "New spell!")
check(page == nil and why == "hidden by the game", "a card the game hides for this row answers at once: " .. tostring(why))
slot.props.ToolTip.props.DataContext = object({})
page, why = opener.control(slot, "New spell!")
check(page == nil and why == "pending", "a hidden card still bound to another row is waited for")
-- Hidden is not empty: the game holds a hotbar slot's card collapsed while it builds it, with the
-- slot's action as its Content (ManagedTooltip; 2026-12-03 on the keyboard, Jump, Dip, Witch Bolt,
-- Sleep and Thunderwave said "No tooltip" at once). Only a hidden card with nothing in it is none.
slot.props.ToolTip.props.DataContext = slotModel
slot.props.ToolTip.props.Content = slotModel
page, why = opener.control(slot, "Jump")
check(page == nil and why == "pending", "a hidden card that holds the row's value is waited for: " .. tostring(why))

-- The pad builds a spell button's card itself when its cursor lands (ShowTooltipOnUIElementCommand),
-- placed on something other than the button, bound to the button's data (2026-12-03,
-- tooltip-watch-1..3: whole within 0.4 s, kept). That card is the row's; the reader must not take
-- it over, which closed it and threw its data away. A card on another row that shares it is not.
local spellRef = object({})
local button = object({ DataContext = spellRef }, {})
local anchor = object({})
local gameCard = object({ IsOpen = true, PlacementTarget = anchor, DataContext = spellRef },
    { object({ Text = "Ice Knife" }), object({ Text = "Throw a shard of ice." }) })
button.props.ToolTip = gameCard
local opened = 0
local quiet = Source.new({
    read = function(o, p) return o.props[p] end, text = text,
    children = function(o) return o.children end,
    visible = function(o) return o.props.IsVisible ~= false and o.props.Visibility ~= "Collapsed" end,
    openTooltip = function() opened = opened + 1; return true end,
}, T)
local got = quiet.control(button, "Ice Knife")
check(got and got.lines[#got.lines].text == "Throw a shard of ice." and opened == 0 and gameCard.props.PlacementTarget == anchor,
    "the card the game built for this row is read where it stands, never taken over")
local otherRow = object({ DataContext = spellRef, ToolTip = gameCard })
gameCard.props.PlacementTarget = otherRow
got = quiet.control(button, "Ice Knife")
check(got == nil and opened == 1, "a shared card on another row with the same data is not this row's")

-- The pad template prints the pin button's prompt above every pinnable card (uiHintContainer,
-- "Untersuchen" in German, 2026-12-03). It is a picture of a button, not part of the card.
local hint = object({ Name = "uiHintContainer" }, { object({ Text = "Examine" }) })
local padCard = object({}, { hint, object({ Text = "Chromatic Orb" }), object({ Text = "Hurl a sphere of energy." }) })
local read = source.capture(padCard, "Chromatic Orb", nil, true)
check(read and #read.lines == 2 and read.lines[1].text == "Chromatic Orb",
    "the pad's pin prompt is not read as a line of the card")

-- A failed resolver still leaves Back available on the same page.
local failed = T.reader(K, {
    translate = function(key, fallback) return fallback or key end, speak = function(s) said[#said + 1] = s end,
    open = function() error("stale native property") end,
})
failed.push(pages.a); failed.key("SPACE")
check(failed.depth() == 1 and said[#said] == "No tooltip", "resolver failure leaves the parent reader usable")
failed.key("ESCAPE")
check(failed.depth() == 0, "resolver failure cannot trap keyboard focus")

local clock, ready, attempts = 0, false, 0
local delayed = T.reader(K, {
    translate = function(key, fallback) return fallback or key end, speak = function(s) said[#said + 1] = s end,
    time = function() return clock end,
    open = function()
        attempts = attempts + 1
        if not ready then return nil, "pending" end
        return T.page("Loaded", { { text = "Rendered by the game." } })
    end,
})
delayed.push(pages.a)
before = #said
delayed.key("SPACE")
check(delayed.depth() == 1 and #said == before, "pending child does not announce No tooltip before layout")
delayed.tick()
check(attempts == 1, "pending native card retries are rate limited")
clock = 100; ready = true; delayed.tick()
check(delayed.depth() == 2 and said[#said] == "Loaded. Rendered by the game.", "child opens after a later native update")
delayed.key("ESCAPE"); ready = false; delayed.key("SPACE"); delayed.key("ESCAPE")
clock = 200; ready = true; delayed.tick()
check(delayed.depth() == 0, "Escape cancels delayed child without reopening the reader")
delayed.push(pages.a); ready = false; delayed.key("SPACE")
clock = 1200; delayed.tick()
check(delayed.depth() == 1 and said[#said] == "No tooltip", "unavailable native card times out with Back still usable")
delayed.key("SPACE"); delayed.clear(); clock = 1400; ready = true; delayed.tick()
check(delayed.depth() == 0, "context cleanup cancels a delayed nested tooltip")
-- Glossary links: <LSTag> markup in raw descriptions and TagTooltip inlines read the
-- game's own title and body handles instead of waiting for its popup.
local G = assert(loadfile(root .. "/lua/a11y-glossary.lua"))()
local data = assert(loadfile(root .. "/lua/a11y-glossarydata.lua"))()
check(data.terms.Advantage and data.terms.SavingThrow and data.terms.Concentration and not data.terms.ArmourClass,
    "generated glossary keeps rule terms and leaves live stat terms to the game's popup")
local LOCA = {
    hAdvTitle = "Advantage", hAdvBody = "Roll twice; see <LSTag Tooltip=\"Disadvantage\">Disadvantage</LSTag>.",
    hDisTitle = "Disadvantage", hDisBody = "Roll twice, keep the lower.",
    hBurnName = "Burning", hBurnBody = "Takes [1] each turn.", hBlessName = "Bless", hBlessBody = "Adds a d4.",
}
local STATS = { BURNING = { DisplayName = "hBurnName", Description = "hBurnBody" },
    Target_Bless = { DisplayName = "hBlessName", Description = "hBlessBody" } }
local env = {
    terms = { Advantage = { "hAdvTitle", "hAdvBody" }, Disadvantage = { "hDisTitle", "hDisBody" } },
    translate = function(h) return LOCA[h] end,
    stat = function(name) return STATS[name] end,
    pages = T,
}
local raw = "Gain <LSTag Tooltip=\"Advantage\">advantage</LSTag> and <LSTag Type=\"Status\" Tooltip=\"BURNING\">Burning</LSTag>"
    .. " and <LSTag Tooltip=\"ArmourClass\">AC</LSTag>, <LSTag Type='Spell' Tooltip='Target_Bless'>Bless</LSTag>,"
    .. " <LSTag Tooltip=\"Advantage\">advantage</LSTag> again, <LSTag Type=\"Text\" TagInfo=\"Warning\">careful</LSTag>."
local tags = G.tags(raw, T.clean)
check(#tags == 4 and tags[1].label == "advantage" and tags[2].target.tagType == "Status"
    and tags[4].target.tag == "Target_Bless", "markup yields one link per term, in reading order, either quote style")
check(G.resolvable(env, "Advantage") and G.resolvable(env, "BURNING", "Status")
    and not G.resolvable(env, "ArmourClass") and not G.resolvable(env, "Gold", "ActionResource"),
    "only terms readable from data are offered")
T.links = function(text)
    local out = {}
    for _, ref in ipairs(G.tags(text, T.clean)) do
        if G.resolvable(env, ref.target.tag, ref.target.tagType) then out[#out + 1] = ref end
    end
    return out
end
local described = T.page("Shove", { { text = raw } })
check(described.lines[1].text:find("^Gain advantage and Burning and AC, Bless, advantage again, careful%.$")
    and #described.lines[1].refs == 3, "raw descriptions keep their words and gain followable glossary links")
local adv = G.page(env, described.lines[1].refs[1].target)
check(adv and adv.title == "Advantage" and adv.lines[1].text == "Roll twice; see Disadvantage."
    and #adv.lines[1].refs == 1, "a glossary page uses the game's title and body and links onward")
local dis = G.page(env, adv.lines[1].refs[1].target)
check(dis and dis.title == "Disadvantage" and dis.lines[1].text == "Roll twice, keep the lower.",
    "glossary pages chain through their own links")
check(G.page(env, described.lines[1].refs[2].target) == nil,
    "a typed description with unfilled game arguments is not spoken with holes")
local bless = G.page(env, described.lines[1].refs[3].target)
check(bless and bless.title == "Bless" and bless.lines[1].text == "Adds a d4.", "spell links read the stats entry")
check(#T.page("Plain", { { text = "Rendered advantage." } }).refs == 0, "rendered text without markup gains no links")
T.links = nil

local glossarySource = Source.new({
    read = function(o, p) return o.props[p] end, text = text,
    children = function(o) return o.children end,
    visible = function(o) return o.props.Visibility ~= "Collapsed" end,
    glossary = function(tag, kind) return G.resolvable(env, tag, kind) end,
}, T)
local term = object({ Text = "advantage", TagTooltip = "Advantage" })
local stat = object({ Text = "Armour Class", TagTooltip = "ArmourClass", ToolTip = object({ Content = "Live card" }) })
local line = object({ Text = "Gain advantage against Armour Class.", Inlines = { term, stat } })
local glossaryPage = glossarySource.capture(object({}, { line }), "Spell")
local first, second = glossaryPage.lines[1].refs[1], glossaryPage.lines[1].refs[2]
check(first.target.glossary and first.target.tag == "Advantage" and not first.target.path,
    "a rendered glossary term needs no native popup or tree path")
check(second.target.path and not second.target.glossary, "live stat terms still follow the game's own card")
print(string.format("%d tooltip page, history, Noesis-source and glossary checks passed", count))
