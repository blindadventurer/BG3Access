-- Keyboard reaction prompt: ReactionDecisionPopup.xaml, ContextName ReactionDecision
-- (Game.pak extracted 2026-11-28). The game asks before an enemy's action whether one of
-- our characters reacts (Shield, Hellish Rebuke, Counterspell, an attack of opportunity
-- chosen to be asked about):
--   InterruptPopup          visible while Data.InterruptEvents has entries
--     InterruptEventRoot    one per event; its first TextBlock renders the event's
--                           Description (CtxTransString), ReactCTA says "Choose a reaction"
--     InterruptorRoot       one per character that can react (DataContext.Character)
--       ReactButton         ToggleButton per ls:VMInterruptDecision, template
--                           InterruptToggleBtnTemplate (DataTemplates.xaml): TextBlock Name,
--                           Costs, AvailableMsg ("spell not prepared"); IsChecked once chosen
--     AcceptReactButton     "Confirm" (InterruptAcceptPlayerCommand)
--     DoNotReactButton      "Do not react" (InterruptDontReactPlayerCommand)
--     ShortPanelReactWaiting  another player is choosing
-- Every choice is the game's own control: Enter presses it, nothing is decided for the
-- player, and Escape is left to the game.
--
-- ReactionDecisionPopup_c.xaml, the pad's twin, shares the ContextName and the view models but
-- not the names, and the graph follows it (the game moves the focus and presses):
--   Root                    visible while an event is asked about
--     EventRoot             the first event: a "Reaction" heading, ReactionTypeText (the
--                           Description), SourceSpell (the spell being cast, focusable, with its
--                           Name), ReactionCTAText ("Choose a reaction.")
--       InterruptorRoot     as on the keyboard, one per character
--         FocusableContent  LSButton per ls:VMInterruptDecision (Reactions_c.xaml): TextBlock
--                           Name, CostTxt and the costs; Decision "Use" once chosen
--     WaitPlayerLabel       another player is choosing
--     ButtonPrompts         SelectBtn (UIAccept), ConfirmReactionsBtn (UITakeAll), ToggleTooltips
--                           (UIShowInfo), SkipReactionsBtn (UICancel), captioned by their Tag
-- The game's cursor is the widget's FocusedElement: a reaction's button or the source spell.
local M = {}
M.WIDGETS = { ReactionDecision = true, ReactionDecisionPopup = true }
M.CONTROLLER = { ReactionDecisionPopup_c = true }
-- A spell slot level as the reaction prompt draws it.
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6, VII = 7, VIII = 8, IX = 9 }
local CHOOSE = "hb49a2b0ag17d5g4171g9060gffc9684f2189" -- "Choose a reaction."
local BUTTONS = { AcceptReactButton = "h7a174735g0099g4ca9ga1f7ga53ad66b1aa4",
    DoNotReactButton = "ha13dce2cgf0cfg4b73g9fb7gc12b29c68a6b",
    -- The pad's prompts, each by its Tag's handle.
    SelectBtn = "hd0c08193ga7f2g4a7eg8225g63748c7b3096", ConfirmReactionsBtn = "h65579315gbc72g4628gb4e1gc765606c63f0",
    ToggleTooltips = "hf8dd4c2fg97e0g4ccdgac1ag3cd1fe5060ef", SkipReactionsBtn = "h6e84ebd2g4056g48b9ga760g3805aaadf1a8" }
-- The two layouts' names for the same parts.
local LAYOUT = {
    ReactionDecisionPopup = { popup = "InterruptPopup", event = "InterruptEventRoot", cta = "ReactCTA",
        option = "ReactButton", waiting = "ShortPanelReactWaiting" },
    ReactionDecisionPopup_c = { popup = "Root", event = "EventRoot", cta = "ReactionCTAText",
        option = "FocusableContent", waiting = "WaitPlayerLabel", spell = "SourceSpell", pad = true },
}

function M.new(ui)
    local read, walk, class, text = ui.read, ui.walk, ui.class, ui.text
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    -- Rendered words under a control, without descending into nested buttons.
    local function words(root, skipButtons)
        local out = {}
        walk(root, function(o)
            if o ~= root and skipButtons and class(o):find("Button", 1, true) then return true end
            if class(o) == "TextBlock" then
                local s = ui.renderedText(o)
                if s and s ~= "" and not s:match("^[%s%p]+$") and s ~= "[ForceUpdate]" then out[#out + 1] = s end
                return true
            end
        end, 2048, 40)
        return out
    end
    local function named(root, name)
        local found
        walk(root, function(o)
            if found then return true end
            if read(o, "Name") == name then found = o; return true end
        end, 4096, 48)
        return found
    end
    local function characterName(dc)
        local character = dc and read(dc, "Character")
        return character and (text(read(character, "Name")) or text(read(character, "DisplayName")))
    end

    local function present(widget)
        local layout = LAYOUT[tostring(read(widget.object, "Name") or "")]
        return layout ~= nil and named(widget.object, layout.popup) ~= nil
    end
    local function inspect(widget)
        local root = widget.object
        local layout = LAYOUT[tostring(read(root, "Name") or "")]
        if not layout then return nil, "unknown reaction prompt layout" end
        local pad = layout.pad == true
        local popup = named(root, layout.popup)
        if not popup then return nil, "no reaction asked" end
        local snapshot = { key = "Reaction", entries = {}, modal = true, repeatNavigation = true,
            stopTitles = { event = ui.translate("Description", "Description"),
                choices = ui.translate("Choices", "Choices"),
                actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") } }
        local bindings, signature = {}, { token(widget.name), token(root) }
        local function add(row, binding)
            if bindings[row.key] then row.key = row.key .. "/" .. (#snapshot.entries + 1) end
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            -- On the pad a choice or a prompt coming alive is the same prompt: said as its state.
            signature[#signature + 1] = token(row.key) .. token(row.label)
                .. (pad and "" or token(row.value) .. token(row.enabled))
        end
        local events, title = 0, nil
        walk(popup, function(event)
            if read(event, "Name") ~= layout.event then return end
            events = events + 1
            -- The event's own sentence and the call to choose come before the characters.
            local lines = 0
            walk(event, function(o)
                local id = read(o, "Name")
                if id == "InterruptorRoot" or class(o):find("Button", 1, true) or class(o):find("ScrollViewer", 1, true) then
                    return true
                end
                -- The spell being reacted to is a place of its own on the pad: the game's focus can
                -- rest on it (and its tooltip opens there).
                if layout.spell and id == layout.spell then
                    local name = table.concat(words(o), ", ")
                    if name ~= "" then
                        add({ key = "event/" .. events .. "/spell", label = name, stop = "event" },
                            { passive = true, control = o, tooltipControl = o })
                    end
                    return true
                end
                if class(o) == "TextBlock" then
                    local s = ui.renderedText(o)
                    if s and s ~= "" and not s:match("^[%s%p]+$") then
                        if id == layout.cta then title = title or s
                        else
                            lines = lines + 1
                            add({ key = "event/" .. events .. "/" .. lines, label = s, stop = "event", role = "Text" },
                                { passive = true, control = o })
                        end
                    end
                    return true
                end
            end, 4096, 48)
            local reactors = 0
            walk(event, function(person)
                if read(person, "Name") ~= "InterruptorRoot" then return end
                reactors = reactors + 1
                local who = characterName(read(person, "DataContext"))
                local options = 0
                walk(person, function(o)
                    if read(o, "Name") ~= layout.option then return end
                    options = options + 1
                    local dc = read(o, "DataContext")
                    -- The spell slot's level shows as a roman numeral, drawn twice on the option:
                    -- it was read as the reaction's name, "II, Hellish Rebuke, II" (2026-12-09).
                    -- It is said once, after the name, as the action bar says a spell's level.
                    local parts, level = {}, nil
                    for _, word in ipairs(words(o)) do
                        local roman = ROMAN[word]
                        if roman then level = level or roman else parts[#parts + 1] = word end
                    end
                    local name = parts[1] or (dc and text(read(dc, "Name")))
                    if not name then return true end
                    local label = who and ui.format("ReactionOption", "%s: %s", who, name) or name
                    local extra = {}
                    for i = 2, #parts do extra[#extra + 1] = parts[i] end
                    if level then extra[#extra + 1] = ui.format("CombatSpellLevel", "level %s spell", level) end
                    local enabled = read(o, "IsEnabled") ~= false and (not dc or read(dc, "Enabled") ~= false)
                    -- The pad's button is no toggle: a chosen reaction's Decision is Use.
                    local chosen = read(o, "IsChecked") == true or (pad and dc ~= nil and tostring(read(dc, "Decision")) == "Use")
                    add({ key = "react/" .. events .. "/" .. reactors .. "/" .. tostring(dc and read(dc, "Id") or name),
                        label = label, value = #extra > 0 and table.concat(extra, ", ") or nil, stop = "choices",
                        selected = chosen, enabled = enabled, activate = not pad, role = "TickBox" },
                        { control = o, tooltipControl = o })
                    if not snapshot.initialKey and enabled then snapshot.initialKey = snapshot.entries[#snapshot.entries].key end
                    return true
                end, 4096, 48)
                return true
            end, 8192, 56)
            return true
        end, 12000, 64)
        if events == 0 then return nil, "reaction prompt opening" end
        walk(popup, function(o)
            local id = read(o, "Name")
            if BUTTONS[id] and class(o):find("Button", 1, true) then
                -- A pad prompt is captioned by its Tag and pressed by the game: say its button.
                local label = pad and (text(read(o, "Tag")) or text(BUTTONS[id])) or words(o)[1] or text(BUTTONS[id])
                if label then
                    add({ key = "button/" .. id, label = label, stop = "actions", activate = not pad,
                        value = pad and ui.promptValue(o) or nil,
                        enabled = read(o, "IsEnabled") ~= false }, { control = o })
                end
                return true
            end
            if id == layout.waiting then
                local s = words(o)[1]
                if s then add({ key = "waiting", label = s, stop = "event", role = "Text" }, { passive = true, control = o }) end
                return true
            end
        end, 12000, 64)
        snapshot.title = title or text(CHOOSE) or ui.translate("CombatReaction", "reaction")
        snapshot.initialKey = snapshot.initialKey or (bindings["button/DoNotReactButton"] and "button/DoNotReactButton")
            or (bindings["button/SkipReactionsBtn"] and "button/SkipReactionsBtn")
            or (snapshot.entries[1] and snapshot.entries[1].key)
        snapshot.context = table.concat(signature)
        return snapshot, bindings
    end
    return { inspect = inspect, present = present }
end
return M
