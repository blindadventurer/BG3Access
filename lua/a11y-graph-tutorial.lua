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
local M = {}
-- The host names widgets by ContextName first (Tutorial, TutorialPopupContext; seen live
-- 2026-11-20), x:Name otherwise.
M.WIDGETS = { Tutorial = true, ModalTutorial = true, TutorialPopupContext = true, TutorialPopup = true }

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

    function T.inspect(widget)
        local root, model = widget.object, read(widget.object, "DataContext")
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
