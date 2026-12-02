-- Tutorial windows from the installed Game.pak:
--   Tutorial.xaml       x:Name ModalTutorial (gui::DCTutorial). TextBlocks Title and TutorialText
--                       (runs generated from Tutorial.Description with the player's key names),
--                       ProgressPanel (step text and two icon buttons: PreviousStep, NextStep) and
--                       TutorialFinishButton (Finish, or Continue bound to NextStep while steps
--                       remain). The game binds ToggleInGameMenu (Escape) to FinishTutorial, so
--                       Escape is left to it.
--   TutorialPopup.xaml  x:Name TutorialPopup. TextBlock txt (Title), the description, and the
--                       buttons Open in Journal and Close (CustomEvent CloseWidget).
-- The widgets can stay in the tree with their content collapsed; only a visible text counts.
--
-- Controller twins, followed: the game presses everything and the graph only speaks.
--   Tutorial_c.xaml       x:Name ModalTutorial_c, ContextName Tutorial. An unnamed title, a
--                         category line (TutorialCategoryStyle), the body from
--                         Tutorial.DescriptionController with the pad's buttons as pictures, and
--                         one prompt (Tag, UIAccept) bound to FinishTutorial. No pages.
--   TutorialPopup_c.xaml  the keyboard's x:Name; told apart by TutorialsList, a tab strip of every
--                         waiting tutorial switched by the bumpers (UITabPrev/UITabNext). The body
--                         is the selected one's, in a ScrollViewer; its "Tutorial n / m" line is
--                         English literal text, so the place is counted from the list instead.
local M = {}
-- The host names widgets by ContextName first (Tutorial, TutorialPopupContext; seen live
-- 2026-11-20), x:Name otherwise.
M.WIDGETS = { Tutorial = true, ModalTutorial = true, TutorialPopupContext = true, TutorialPopup = true }
M.CONTROLLER = { ModalTutorial_c = true, TutorialPopup = "TutorialsList" }
-- TutorialCategoryStyle's captions (DataTemplates.xaml): General, Combat, Gameplay, Character,
-- Exploration. The same on every hint of its kind, and no part of the hint.
local CATEGORY = { "he162765ega290g4934ga287g65430dcac222", "h470a1dcfg4daag4f70g8f74g7c40dd9e56fe",
    "h1e323305g61b3g4f01gb4dag9f9e4d9cf670", "h3c4dec9bgf673g4967gb69ag4a143056e291",
    "h4447b265g36e8g4ed2g9f91g96dcd20dd041" }

-- A sentence the game generates with input pictures in it (CtxTransStringRunGeneratorBehavior
-- with NamedParamInputEvents): each named parameter is an InlineUIContainer whose ContentControl
-- holds the input event, drawn as the pad's button or, on the keyboard templates, as a TextBlock
-- of its Shortcut. Rendered text leaves a hole there ("Use , to rotate the camera", heard live
-- 2026-12-02). This says ui.inputName(event) in its place: the button or key. Shared with the
-- loading screen's tips (a11y-startup.lua). Returns the text and how many pictures it named.
function M.inputGlyphText(ui, object)
    local inlines = ui.read(object, "Inlines")
    if not inlines or #inlines == 0 then return ui.renderedText(object), 0 end
    local parts, named = {}, 0
    for i = 1, math.min(#inlines, 2048) do
        local child = ui.read(inlines[i], "Child")
        local name
        if child then
            for _, property in ipairs({ "Content", "DataContext" }) do
                local event = ui.read(child, property)
                if event and type(event) ~= "string" and ui.read(event, "IEventID") ~= nil then
                    name = ui.inputName(event)
                    break
                end
            end
        end
        if name then
            parts[#parts + 1] = " " .. name .. " "
            named = named + 1
        else parts[#parts + 1] = ui.renderedText(inlines[i]) end
    end
    -- The picture sat before punctuation without a space of its own: "Use A, to ...".
    local joined = table.concat(parts):gsub("%s+([,%.;:!?])", "%1")
    return joined, named
end

function M.new(ui)
    local read, walk, class = ui.read, ui.walk, ui.class
    local T = {}
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    local function clean(value)
        if not value then return nil end
        value = value:gsub("<[Bb][Rr]%s*/?>", ". "):gsub("<[^<>]->", "")
            :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return value ~= "" and not value:find("%[%d+%]") and value or nil
    end

    -- Visible texts outside buttons, in tree order, and the buttons.
    local function gather(root)
        local found = { texts = {}, buttons = {} }
        -- Buttons end their branch, so only the progress panel needs inheriting.
        local inProgress = {}
        walk(root, function(object, _, parent)
            local kind, name = class(object), read(object, "Name")
            local progress = name == "ProgressPanel" or (parent ~= nil and inProgress[tostring(parent)] == true)
            if progress then inProgress[tostring(object)] = true end
            if kind:find("Button", 1, true) and not kind:find("RepeatButton", 1, true) then
                found.buttons[#found.buttons + 1] = { object = object, name = name, progress = progress }
                return true
            end
            if kind:match("TextBlock$") then
                local value = clean(ui.renderedText(object))
                if value then
                    found.texts[#found.texts + 1] = { object = object, name = name, text = value,
                        progress = progress }
                end
                return true
            end
        end, 6000, 64)
        return found
    end

    function T.present(widget)
        local ok, found = pcall(gather, widget.object)
        return ok and #found.texts > 0
    end

    -- Sentences, without doubling the punctuation a part already ends with.
    local function sentences(parts)
        local out = ""
        for _, part in ipairs(parts) do
            if out == "" then out = part
            else out = out .. (out:find("[%.!?…:]$") and " " or ". ") .. part end
        end
        return out
    end
    -- A controller description puts each pad button in as a picture: an inline container whose
    -- ContentControl holds the input event (IEventID). Say the button's name in its place.
    local glyphs = { read = read, renderedText = ui.renderedText,
        inputName = function(event) return ui.buttonName and ui.buttonName(read(event, "IEventID")) end }
    local function inputGlyphText(object) return clean((M.inputGlyphText(glyphs, object))) end
    -- A prompt on a controller window: its caption and the pad button the game binds to it.
    local function prompt(object)
        local label = clean(ui.label(object))
        local pad = ui.buttonName and ui.buttonName(read(object, "BoundEvent"))
        return label, pad, label and pad and ui.format("PadPrompt", "%s, %s", label, pad) or label
    end
    -- Both controller windows: one passive text and their prompts, which the game presses.
    local function controllerSnapshot(widget, key, title, text, bodyObject, prompts, signature)
        local root = widget.object
        local snapshot = { key = key, title = title, entries = {}, modal = true, noGameFocus = true,
            stopTitles = { text = title, actions = ui.translate("TutorialActions", "Tutorial actions") } }
        local bindings = {}
        snapshot.entries[1] = { key = "text", label = text, stop = "text", role = "Text", speechRole = false }
        bindings.text = { passive = true, control = bodyObject or root, document = bodyObject ~= nil,
            documentControl = bodyObject }
        local said = {}
        for i, object in ipairs(prompts) do
            local label, pad, spoken = prompt(object)
            if label then
                local entryKey = "button/" .. (read(object, "Name") or i)
                snapshot.entries[#snapshot.entries + 1] = { key = entryKey, label = label, value = pad, stop = "actions",
                    role = "Button", speechRole = false, enabled = read(object, "IsEnabled") ~= false }
                bindings[entryKey] = { control = object }
                said[#said + 1] = spoken
                signature[#signature + 1] = token(entryKey) .. token(label)
            end
        end
        snapshot.context = table.concat(signature)
        return snapshot, bindings, said
    end
    -- Tutorial_c: read whole when it opens, like the keyboard window, with its prompt.
    local function modalController(widget, model)
        if model and read(model, "IsInitialized") == false then return nil, "tutorial hidden" end
        local found = gather(widget.object)
        if #found.texts == 0 then return nil, "tutorial hidden" end
        local skip = {}
        for _, handle in ipairs(CATEGORY) do
            local caption = ui.translate(handle)
            if caption then skip[caption] = true end
        end
        local title, body, bodyObject = found.texts[1].text, {}, nil
        for i = 2, #found.texts do
            local item = found.texts[i]
            if not skip[item.text] then
                body[#body + 1] = inputGlyphText(item.object) or item.text
                bodyObject = bodyObject or item.object
            end
        end
        local text = #body > 0 and sentences(body) or title
        local prompts = {}
        for _, button in ipairs(found.buttons) do prompts[#prompts + 1] = button.object end
        local snapshot, bindings, said = controllerSnapshot(widget, "Tutorial", title, text, bodyObject, prompts,
            { token(widget.name), token(widget.object), token(model), token(title), token(text) })
        table.insert(said, 1, text)
        table.insert(said, 1, title)
        local spoken = sentences(said)
        snapshot.quietAttach, snapshot.quietUpdates = true, true
        snapshot.passiveScope = "tutorial/" .. token(widget.name) .. token(widget.object)
        snapshot.passiveSpeech = { key = token(title) .. token(text), text = spoken }
        return snapshot, bindings
    end
    -- TutorialPopup_c: the bumpers move the selection; each tutorial is said whole as it comes
    -- up, with its place among them, and the window's prompts after it.
    local function popupController(widget, model)
        local root = widget.object
        local tabs, selectedIndex, bodyObject, prompts = {}, nil, nil, {}
        walk(root, function(object)
            local kind, name = class(object), read(object, "Name")
            if name == "TutorialsList" then
                selectedIndex = tonumber(read(object, "SelectedIndex"))
                walk(object, function(child)
                    if class(child):match("ListBoxItem$") then
                        local caption
                        walk(child, function(part)
                            if read(part, "Name") == "txt" then caption = clean(ui.renderedText(part)); return true end
                        end, 200, 16)
                        tabs[#tabs + 1] = { title = caption, selected = read(child, "IsSelected") == true }
                        return true
                    end
                end, 2000, 32)
                return true
            end
            if kind:match("ScrollViewer$") then
                walk(object, function(child)
                    if not bodyObject and class(child):match("TextBlock$") then bodyObject = child; return true end
                end, 2000, 32)
                return true
            end
            if kind:find("Button", 1, true) then
                local event = read(object, "BoundEvent")
                if event ~= "UITabPrev" and event ~= "UITabNext" then prompts[#prompts + 1] = object end
                return true
            end
        end, 6000, 64)
        if #tabs == 0 then return nil, "tutorial hidden" end
        local place
        for i, tab in ipairs(tabs) do if tab.selected then place = i end end
        place = place or (selectedIndex and selectedIndex + 1) or 1
        local current = tabs[place] or tabs[1]
        local title = current.title or ui.translate("TutorialTitle", "Tutorial")
        local text = bodyObject and inputGlyphText(bodyObject) or title
        local snapshot, bindings, said = controllerSnapshot(widget, "TutorialPopup", title, text, bodyObject, prompts,
            { token(widget.name), token(root), token(model), token(place), token(title), token(text) })
        local heading = #tabs > 1 and (title .. ", " .. ui.format("PositionOf", "%s of %s", place, #tabs)) or title
        table.insert(said, 1, text)
        table.insert(said, 1, heading)
        -- No focus to land on: the title holds all of it, said on each change of tutorial.
        snapshot.title = sentences(said)
        -- The description is generated after the selection moves; let the pair settle first.
        snapshot.attachDelay = 150
        return snapshot, bindings
    end

    function T.inspect(widget)
        local root, model = widget.object, read(widget.object, "DataContext")
        local rootName = tostring(read(root, "Name") or "")
        local claim = M.CONTROLLER[rootName]
        if claim == true and rootName:match("_c$") then return modalController(widget, model) end
        if type(claim) == "string" and ui.hasNamed and ui.hasNamed(root, claim) then return popupController(widget, model) end
        local found = gather(root)
        if #found.texts == 0 then return nil, "tutorial hidden" end
        local modal = widget.name == "Tutorial" or widget.name == "ModalTutorial"
        local title, step, body, bodyObject = nil, nil, {}, nil
        for _, item in ipairs(found.texts) do
            if not title and (item.name == "Title" or item.name == "txt") then title = item.text
            elseif item.progress then step = step or item.text
            else
                body[#body + 1] = item.text
                bodyObject = bodyObject or item.object
            end
        end
        title = title or ui.translate("TutorialTitle", "Tutorial")
        local text = table.concat(body, ". ")
        if text == "" then text = title end
        local snapshot = { key = modal and "Tutorial" or "TutorialPopup", title = title, entries = {},
            quietAttach = true, quietUpdates = true, repeatNavigation = true, modal = true,
            stopTitles = { text = title, actions = ui.translate("TutorialActions", "Tutorial actions") } }
        local bindings, signature = {}, { token(widget.name), token(root), token(model), token(title),
            token(step), token(text) }
        local function add(row, binding)
            row.speechRole = false
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            binding.enabled = row.enabled ~= false
            signature[#signature + 1] = token(row.key) .. token(row.label) .. token(row.enabled)
        end
        add({ key = "text", label = text, stop = "text", role = "Text" },
            { passive = true, control = bodyObject or root, document = bodyObject ~= nil,
              documentControl = bodyObject })
        local progress = 0
        for _, button in ipairs(found.buttons) do
            local object = button.object
            local label = clean(ui.label(object))
            if button.progress then
                progress = progress + 1
                label = progress == 1 and ui.translate("TutorialPrevious", "Previous page")
                    or ui.translate("TutorialNext", "Next page")
            end
            if label then
                local key = "button/" .. (button.name or (button.progress and ("progress" .. progress))
                    or tostring(#snapshot.entries))
                if bindings[key] then key = key .. "/" .. #snapshot.entries end
                add({ key = key, label = label, stop = "actions", role = "Button", activate = true,
                    enabled = read(object, "IsEnabled") ~= false }, { control = object })
                if not modal and read(object, "CommandParameter") == "CloseWidget" then snapshot.back = key end
            end
        end
        -- Spoken whole when the window opens or turns a page; browsing stays on the
        -- entries, so Enter on Continue keeps focus there for the next page.
        local spoken = step and (title .. ". " .. step .. ". " .. text) or (title .. ". " .. text)
        snapshot.passiveScope = "tutorial/" .. token(widget.name) .. token(root)
        snapshot.passiveSpeech = { key = token(title) .. token(step) .. token(text), text = spoken }
        snapshot.initialKey = "text"
        snapshot.context = table.concat(signature)
        return snapshot, bindings
    end
    return T
end
return M
