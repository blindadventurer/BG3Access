-- DialogueTemplates, DialogueHistory and ActiveRoll from the installed Game.pak.
-- Read rendered text and invoke authored controls. Never choose by a filtered
-- list index, reconstruct CtxAnswer, or read a roll result before ResultReady.
local M = {}
function M.new(ui)
    local read, walk, class = ui.read, ui.walk, ui.class
    local D = {}
    local function clean(value)
        value = ui.text(value)
        if not value then return nil end
        value = value:gsub("<[Bb][Rr]%s*/?>", ". "):gsub("<[^<>]->", "")
            :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return value ~= "" and not value:find("%[%d+%]") and value or nil
    end
    local function rendered(object) return object and clean(ui.renderedText(object)) end
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    local function texts(object)
        local out = {}
        if object then walk(object, function(child)
            local word = rendered(child)
            if word then out[#out + 1] = word; return true end
        end, 4096, 64) end
        if #out == 0 then return nil end
        -- Join as sentences without doubling the punctuation a text already ends with.
        local joined = out[1]
        for i = 2, #out do
            joined = joined .. (joined:find("[%.!?…:]$") and " " or ". ") .. out[i]
        end
        return joined
    end
    function D.inspect(widget)
        local history = widget.name == "DialogueHistory" or widget.name == "DialogueHistory_c"
        local roll = widget.name == "ActiveRoll" or widget.name == "ActiveRoll_c"
        local root, model = widget.object, read(widget.object, "DataContext")
        local landmarks, buttons, lists = {}, {}, {}
        local editing = false
        walk(root, function(object)
            local kind, name = class(object), read(object, "Name")
            if kind:find("TextBox", 1, true) or kind:find("PasswordBox", 1, true) then
                if read(object, "IsKeyboardFocused") == true then editing = true end
            end
            if name then landmarks[name] = object end
            if kind:match("ListBox$") then lists[#lists + 1] = object end
            if kind:find("Button", 1, true) and not kind:find("RepeatButton", 1, true) then
                buttons[#buttons + 1] = object
            end
        end, 12000, 72)
        if editing then return nil, "dialogue text editing" end
        local title = history and ui.translate("he9e4a39fg8a5dg4ac5gacffgaea214260c69", "Dialogue History")
            or roll and ui.translate("DialogueSkillCheck", "Skill check")
            or ui.translate("Dialogue", "Dialogue")
        local snapshot = { key = history and "DialogueHistory" or roll and "ActiveRoll" or "Dialogue",
            title = title, entries = {}, resetFocus = not history, quietAttach = not history,
            quietUpdates = not history, modal = history or roll, repeatNavigation = true,
            stopTitles = { line = title, replies = ui.translate("DialogueReplies", "Replies"),
                actions = ui.translate("DialogueActions", "Dialogue actions"),
                bonuses = ui.translate("DialogueBonuses", "Bonuses"), history = title } }
        local bindings, signature = {}, { token(widget.name), token(root), token(model) }
        local inputEnabled = read(root, "HasInputEnabled") ~= false and read(root, "IsEnabled") ~= false
            and (not roll or read(model, "CanRespondToCommands") ~= false)
        local function add(key, label, stop, binding, enabled)
            if not label then return end
            local row = { key = key, label = label, stop = stop, role = binding.passive and "Text" or "Button",
                enabled = enabled ~= false, activate = not binding.passive, speechRole = false,
                speechPosition = stop == "replies" or stop == "history" }
            snapshot.entries[#snapshot.entries + 1], bindings[key] = row, binding
            binding.enabled = row.enabled
            signature[#signature + 1] = token(key) .. token(label) .. token(binding.model)
                .. token(row.enabled) .. token(binding.control)
            return row
        end
        local function passive(key, label, stop, object)
            return add(key, label, stop, { passive = true, control = object or root, document = object ~= nil })
        end
        local function button(key, object, label, stop, extra)
            local binding = extra or {}
            binding.control = object
            return add(key, label or clean(ui.label(object)), stop or "actions", binding,
                inputEnabled and read(object, "IsEnabled") ~= false)
        end
        if history then
            -- The history's ItemsControl formats BodyText; skip its developer
            -- filename, heading, and button captions. Keep repeated lines.
            local index = 0
            walk(root, function(object)
                if class(object):match("TextBlock$") and read(object, "DataContext") ~= model then
                    local dc = read(object, "DataContext")
                    if dc and read(dc, "BodyText") ~= nil then
                        local line = rendered(object)
                        if line then index = index + 1; passive("history/" .. index, line, "history", object) end
                        return true
                    end
                end
            end, 12000, 72)
            for _, object in ipairs(buttons) do
                if read(object, "CommandParameter") == "CloseDialogueHistory" then
                    button("close", object, ui.translate("hff1685e4g3845g4846g99bfg219ae73ce55d", "Close"))
                    snapshot.back = "close"
                    break
                end
            end
        elseif not roll then
            local body = landmarks.TextBodyContainer
            local line = rendered(body)
            local active = landmarks.AnswersContainer and read(landmarks.AnswersContainer, "DataContext")
                or landmarks.DialogueContainer and read(landmarks.DialogueContainer, "DataContext")
            -- Only what the game shows: the line is collapsed with subtitles off
            -- (ShowSubtitles, ActiveDialogue.ShowSubtitle), and its speakerName span is
            -- filled only with the DisplaySpeaker option.
            passive("line", line or title, "line", body)
            snapshot.passiveSpeech = line and { key = token(active) .. token(line), text = line } or nil
            snapshot.passiveScope = "dialogue/" .. token(root) .. token(active)
            signature[#signature + 1] = token(active) .. token(line)
            local answerRoot = landmarks.AnswersContainer or landmarks.answerList or landmarks.continueList
            local replyCount = 0
            if answerRoot and (not active or read(active, "ShowAnswers") ~= false) then
                local replies, ownerLists = {}, {}
                walk(answerRoot, function(object, depth, parent)
                    ownerLists[object] = class(object):match("ListBox$") and object or ownerLists[parent]
                    if class(object):match("ListBoxItem$") then
                        local reply, control, content = read(object, "DataContext"), nil, nil
                        walk(object, function(child)
                            if read(child, "Name") == "AnswerText" then content = child end
                            if class(child):match("LSButton$") then control = child end
                        end, 2048, 48)
                        local label = rendered(content)
                        local index = reply and read(reply, "AnswerIdx")
                        if label then replies[#replies + 1] = { index = tonumber(index), order = #replies + 1,
                            list = ownerLists[object], object = object,
                            model = reply, control = control, content = content, label = label } end
                        return true
                    end
                end, 12000, 64)
                table.sort(replies, function(a, b)
                    return (a.index or a.order) < (b.index or b.order)
                end)
                for i, reply in ipairs(replies) do
                    -- Button.CommandParameter is the actual answer model. Enter
                    -- runs SelectAnswerCommand, independently of IsSelected.
                    local key = "reply/" .. (reply.index or i)
                    if bindings[key] then key = key .. "/" .. i end
                    add(key, reply.label, "replies", { control = reply.control, model = reply.model,
                        container = reply.object, list = reply.list, hoverOnly = true,
                        hover = reply.control, tooltipControl = reply.content, document = true,
                        documentControl = reply.content, noRealize = true },
                        inputEnabled and reply.control ~= nil and read(reply.object, "IsEnabled") ~= false
                            and read(reply.control, "IsEnabled") ~= false)
                    if not snapshot.initialKey then snapshot.initialKey = key end
                    replyCount = replyCount + 1
                end
            end
            -- During a voiced line there may be no reply to inspect. Let the
            -- game's Space/UISkipDialog binding perform its native skip.
            snapshot.nativeSpace = replyCount == 0
            local actions = {
                btnMenu = { "GameMenu", "Game menu" },
                btnHistory = { "he9e4a39fg8a5dg4ac5gacffgaea214260c69", "Dialogue History" },
                DialogueHistoryButton = { "he9e4a39fg8a5dg4ac5gacffgaea214260c69", "Dialogue History" },
                btnTrade = { "he4fdff4dga552g4023gb49bg333f39b77015", "Trade" },
                TradeButton = { "he4fdff4dga552g4023gb49bg333f39b77015", "Trade" },
                btnAttack = { "hc2b3a4e3ge669g4919ga291ged7ebad9c1b1", "Attack" },
                AttackButton = { "hc2b3a4e3ge669g4919ga291ged7ebad9c1b1", "Attack" },
                btnStopListening = { "h300e48e5g689dg4133gbf34gd245a53eac06", "Stop Listening" },
                StopListeningButton_Main = { "h300e48e5g689dg4133gbf34gd245a53eac06", "Stop Listening" },
            }
            for _, object in ipairs(buttons) do
                local name, action = read(object, "Name"), actions[read(object, "Name")]
                if action then
                    button("action/" .. name, object, clean(ui.label(object)) or ui.translate(action[1], action[2]))
                end
            end
            snapshot.initialKey = snapshot.initialKey or "line"
        else
            local state = read(model, "RollState")
            local ready = state == "ResultReady" or state == "Finished"
            -- Only stable phases change input context. Hidden precomputed
            -- FinalResult/Success must never enter a signature or announcement.
            signature[#signature + 1] = token(state)
            local header = texts(landmarks.headerSection)
            passive("check", header or title, "line", landmarks.headerSection)
            local target = tonumber(read(model, "TargetNumber"))
            if target then passive("target", ui.format("DialogueTarget", "Difficulty class %s", target), "line") end
            local result
            if ready then
                local final, success = tonumber(read(model, "FinalResult")), read(model, "Success")
                if final and type(success) == "boolean" then
                    result = ui.format("DialogueRollResult", "%s. Rolled %s",
                        success and ui.translate("hc8aa88d2g41f9g49d5ga0fbgfd343e4c5353", "Success")
                            or ui.translate("hd26939aeg1617g490ag8118g82040da0d566", "Failure"), final)
                    passive("result", result, "line")
                end
            end
            snapshot.passiveScope = "roll/" .. token(root) .. token(model)
            snapshot.passiveSpeech = result and { key = token(result), text = result }
                or header and { key = "setup", text = target and (header .. ". " .. ui.format("DialogueTarget", "Difficulty class %s", target)) or header }
            if landmarks.DieHolder and (state == "WaitForStart" or state == "WaitForReRoll") then
                button("roll", landmarks.DieHolder, ui.translate("h7bb9bbfbg5fc0g4728g9947g9a9e6c862e93", "Roll Dice"), "actions",
                    { mouseClick = true, hoverOnly = true })
            end
            -- Modifier rows contain localized names and actual displayed dice
            -- values. The available/selected boost templates use MouseDown.
            local bonusIndex = 0
            for _, list in ipairs(lists) do
                if read(list, "Name") ~= "DiceStyleList" then
                    walk(list, function(object)
                        if not class(object):match("ListBoxItem$") then return end
                        bonusIndex = bonusIndex + 1
                        local content = texts(object)
                        local available = read(list, "Name") == "boostmodlist"
                        local selected = read(list, "Name") == "selectedboostmodlist"
                        local press
                        if available or selected then
                            -- Both templates put the action on their first Grid.
                            for _, child in ipairs(ui.children(object)) do
                                if class(child):match("Grid$") then press = child; break end
                            end
                        end
                        if press and not ready then
                            local row = button("bonus/" .. bonusIndex, press, content, "bonuses",
                                { mousePress = true, hoverOnly = true, tooltipControl = press })
                            if row and (read(object, "IsEnabled") == false
                                or read(read(object, "DataContext"), "IsDisabled") == true) then
                                row.enabled, bindings[row.key].enabled = false, false
                                signature[#signature + 1] = token(row.key) .. "disabled"
                            end
                        else passive("bonus/" .. bonusIndex, content, "bonuses", object) end
                        return true
                    end, 10000, 64)
                end
            end
            local allowed = { AddBonusButton = true, CloseBoostListButton = true,
                RollAgainButton = true, TryAgainButton = true, ContinueBtn = true, SuccessButtons = true,
                CloseButton = true, CloseButton_2 = true }
            for _, object in ipairs(buttons) do
                local name = read(object, "Name")
                if allowed[name] then
                    local label = clean(ui.label(object))
                    if name == "CloseBoostListButton" or name == "CloseButton" or name == "CloseButton_2" then
                        label = label or ui.translate("hff1685e4g3845g4846g99bfg219ae73ce55d", "Close")
                    end
                    button("action/" .. name, object, label, "actions")
                end
            end
            snapshot.initialKey = "check"
        end
        if #snapshot.entries == 0 then return nil, "empty dialogue screen" end
        -- A graph stop is one contiguous group. Dice actions are discovered
        -- before and after the modifiers, so group them before building.
        local rank = { line = 1, replies = 2, bonuses = 3, history = 1, actions = 4 }
        for i, row in ipairs(snapshot.entries) do row.order = i end
        table.sort(snapshot.entries, function(a, b)
            if a.stop ~= b.stop then return rank[a.stop] < rank[b.stop] end
            return a.order < b.order
        end)
        snapshot.context = table.concat(signature)
        return snapshot, bindings
    end
    return D
end
return M
