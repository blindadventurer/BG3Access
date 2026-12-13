-- DialogueTemplates, DialogueHistory and ActiveRoll from the installed Game.pak.
-- Read rendered text and invoke authored controls. Never choose by a filtered
-- list index, reconstruct CtxAnswer, or read a roll result before ResultReady.
local M = {}
-- Controller twins the graph follows; the game drives them and the graph only speaks.
--   Dialogue_c.xaml      ContextName Dialogue, the same DialogueTemplates body. No Noesis focus:
--                        the highlighted reply is ActiveDialogue.LocalHighlightedAnswer, bound to
--                        answerList.SelectedItem, so the row with IsSelected is the cursor.
--   ActiveRoll_c.xaml    the keyboard's x:Name and ContextName; told apart by MainRollPanel, its
--                        MoveFocus scope. The widget's FocusedElement is the row in focus: a
--                        modifier, an added bonus, or a party member's bonus in BoostList.
--   DialogueHistory_c    the keyboard's x:Name and no ContextName; told apart by bgFade. Nothing
--                        in it takes focus (the right stick scrolls), so it is read from its
--                        most recent line when it opens, and the d-pad walks the lines.
--   RestPanel_c.xaml     controller only (the keyboard has these on the hotbar): RestOptionsList
--                        of CampItem, ShortRestItem, LongRestItem, FastTravelItem, with the
--                        selected option's OptionDescription and OptionWarning beside it.
--   Book_c.xaml          ContextName Book, as the keyboard's Book.xaml. Both are one property:
--                        `ls:LSBook Text="{Binding BookFullText}"` lays the pages out itself, so
--                        the tree holds no strings and the model holds the whole text, every
--                        page at once. Nothing takes focus; the d-pad walks the paragraphs, as
--                        on the history. The title is the item it was opened from (SourceItem).
M.CONTROLLER = { Dialogue_c = true, ActiveRoll = "MainRollPanel", DialogueHistory = "bgFade",
    RestPanel_c = true, Book_c = true }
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
    local sentences = ui.sentences
    local function texts(object)
        local out = {}
        if object then walk(object, function(child)
            local word = rendered(child)
            if word then out[#out + 1] = word; return true end
        end, 4096, 64) end
        if #out == 0 then return nil end
        return sentences(out)
    end
    -- The rest panel on the pad. The game moves the selection with UIUp/UIDown and acts on A;
    -- the description beside the list is the selected option's, so it is said with it.
    local function restPanel(widget)
        local root = widget.object
        local title = ui.translate("RestPanel", "Rest")
        local snapshot = { key = "RestPanel", title = title, entries = {}, modal = true,
            stopTitles = { options = title } }
        local bindings, signature = {}, { token(root) }
        local options, prompts, description, warning, accept = {}, {}, nil, nil, nil
        walk(root, function(object)
            local kind, name = class(object), read(object, "Name")
            if kind:match("ListBoxItem$") then
                local caption
                walk(object, function(child)
                    if read(child, "Name") == "PageName" then caption = rendered(child); return true end
                end, 400, 24)
                if caption then
                    options[#options + 1] = { object = object, name = name, label = caption,
                        selected = read(object, "IsSelected") == true }
                end
                return true
            end
            if name == "OptionDescription" then description = rendered(object); return true end
            if name == "OptionWarning" then warning = rendered(object); return true end
            if kind:find("Button", 1, true) then
                if name ~= "prevButton" and name ~= "nextButton" then
                    prompts[#prompts + 1] = object
                    if name == "AcceptButton" then accept = object end
                end
                return true
            end
        end, 6000, 64)
        if #options == 0 then return nil, "rest panel opening" end
        for i, option in ipairs(options) do
            local key = "option/" .. (option.name or i)
            local row = { key = key, label = option.label, stop = "options", role = "Text", speechRole = false }
            if option.selected then
                snapshot.focusKey = key
                local about = {}
                if description then about[#about + 1] = description end
                if warning then about[#about + 1] = warning end
                if #about > 0 then row.value = sentences(about) end
                if accept and read(accept, "IsEnabled") == false then row.enabled = false end
            end
            snapshot.entries[#snapshot.entries + 1], bindings[key] = row, { passive = true, control = option.object }
            signature[#signature + 1] = token(key) .. token(option.label)
        end
        for i, object in ipairs(prompts) do
            local label = clean(ui.label(object))
            if label then
                local key = "action/" .. (read(object, "Name") or i)
                snapshot.entries[#snapshot.entries + 1] = { key = key, label = label, value = ui.promptValue(object),
                    stop = "actions", role = "Button", speechRole = false, enabled = read(object, "IsEnabled") ~= false }
                bindings[key] = { control = object }
            end
        end
        snapshot.context = table.concat(signature)
        return snapshot, bindings
    end
    function D.inspect(widget)
        local rootName = tostring(read(widget.object, "Name") or "")
        if rootName == "RestPanel_c" then return restPanel(widget) end
        local history = widget.name == "DialogueHistory" or widget.name == "DialogueHistory_c"
        local roll = widget.name == "ActiveRoll" or widget.name == "ActiveRoll_c"
        local book = widget.name == "Book" or widget.name == "Book_c" or rootName == "Book_c"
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
        -- The controller twin the host follows: the game moves the cursor and presses everything.
        local claim = M.CONTROLLER[rootName]
        local controller = (claim == true and rootName:match("_c$") ~= nil)
            or (type(claim) == "string" and landmarks[claim] ~= nil)
        local bookTitle = book and ui.text(read(read(model, "SourceItem"), "Name"))
        local title = book and (bookTitle and ui.format("BookTitle", "Book: %s", bookTitle)
                or ui.translate("h44594f10g00bdg4c81g930cgf3789dcbf57d", "Note"))
            or history and ui.translate("he9e4a39fg8a5dg4ac5gacffgaea214260c69", "Dialogue History")
            or roll and ui.translate("DialogueSkillCheck", "Skill check")
            or ui.translate("Dialogue", "Dialogue")
        -- On the pad a moved highlight is the player's own move: it is said, where the keyboard
        -- path says what its own arrows reach.
        local reading = history or book
        local snapshot = { key = book and "Book" or history and "DialogueHistory" or roll and "ActiveRoll" or "Dialogue",
            title = title, entries = {}, resetFocus = not reading, quietAttach = not reading,
            quietUpdates = not reading and not controller, modal = reading or roll, repeatNavigation = true,
            stopTitles = { line = title, replies = ui.translate("DialogueReplies", "Replies"),
                actions = ui.translate("DialogueActions", "Dialogue actions"),
                modifiers = ui.translate("DialogueModifiers", "Modifiers"),
                added = ui.translate("DialogueBonusesAdded", "Added bonuses"),
                available = ui.translate("DialogueBonusesAvailable", "Available bonuses"), history = title, book = title } }
        local bindings, signature = {}, { token(widget.name), token(root), token(model) }
        local inputEnabled = read(root, "HasInputEnabled") ~= false and read(root, "IsEnabled") ~= false
            and (not roll or read(model, "CanRespondToCommands") ~= false)
        -- A page can hold one control twice: the keyboard book closes from its cross and from the
        -- dark surround (Book.xaml BookCloseBtn and ModalClose, both CloseWidget), and the pad
        -- book has two PickupBtn (Book_c.xaml). The first stands; a key made twice leaves the
        -- whole screen unbuilt (2026-12-08: the keyboard book was silent, "empty graph").
        local function add(key, label, stop, binding, enabled)
            if not label or bindings[key] then return end
            local row = { key = key, label = label, stop = stop, role = binding.passive and "Text" or "Button",
                enabled = enabled ~= false, activate = not binding.passive and not controller, speechRole = false,
                speechPosition = stop == "replies" or stop == "history" or stop == "book" }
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
            -- Some of its text blocks carry a plain string as DataContext. Only objects are
            -- compared with the model: the extender lets a C++ object's __eq answer even
            -- against a string, and it raises there, which left the history silent
            -- (2026-12-13, "expected a light C++ object, got string").
            walk(root, function(object)
                local dc = class(object):match("TextBlock$") and read(object, "DataContext")
                if (type(dc) == "userdata" or type(dc) == "table") and dc ~= model then
                    if read(dc, "BodyText") ~= nil then
                        local line = rendered(object)
                        if line then index = index + 1; passive("history/" .. index, line, "history", object) end
                        return true
                    end
                end
            end, 12000, 72)
            -- On the pad nothing here takes focus: open on the line said last, where the
            -- conversation stands. The d-pad then walks the lines (the graph's own cursor).
            if controller and index > 0 then snapshot.focusKey, snapshot.padBrowse = "history/" .. index, "history" end
            for _, object in ipairs(buttons) do
                if read(object, "CommandParameter") == "CloseDialogueHistory" then
                    local row = button("close", object, ui.translate("hff1685e4g3845g4846g99bfg219ae73ce55d", "Close"))
                    if row and controller then row.value = ui.promptValue(object) end
                    snapshot.back = "close"
                    break
                end
            end
        elseif book then
            -- Every page at once, cut where a listener can breathe (A.paragraphs). The book
            -- opens on its first paragraph; arrows on the keyboard and the d-pad on the pad walk
            -- the rest, each with its place.
            local text = read(model, "BookFullText")
            for i, line in ipairs(ui.paragraphs and ui.paragraphs(type(text) == "string" and text or "") or {}) do
                passive("book/" .. i, line, "book")
            end
            if not snapshot.entries[1] then return nil, "book opening" end
            snapshot.initialKey = "book/1"
            if controller then snapshot.focusKey, snapshot.padBrowse = "book/1", "book" end
            signature[#signature + 1] = token(text)
            for _, object in ipairs(buttons) do
                local name = read(object, "Name")
                if read(object, "CommandParameter") == "CloseWidget" then
                    local row = button("close", object, ui.translate("hff1685e4g3845g4846g99bfg219ae73ce55d", "Close"))
                    if row and controller then row.value = ui.promptValue(object) end
                    snapshot.back = "close"
                elseif name == "PickupBtn" then
                    local row = button("action/pickup", object)
                    if row and controller then row.value = ui.promptValue(object) end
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
                            list = ownerLists[object], object = object, selected = read(object, "IsSelected") == true,
                            model = reply, control = control, content = content, label = label } end
                        return true
                    end
                end, 12000, 64)
                table.sort(replies, function(a, b)
                    return (a.index or a.order) < (b.index or b.order)
                end)
                -- The pad's cursor is the game's highlight: the selected row, else the reply the
                -- model says is highlighted (continueList's single row is selected in the XAML).
                local highlighted = controller and active and read(active, "LocalHighlightedAnswer") or nil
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
                    if controller and reply.selected then
                        snapshot.focusKey, snapshot.focusSource = key, "IsSelected"
                    elseif controller and not snapshot.focusKey and highlighted ~= nil
                        and (tostring(highlighted) == tostring(reply.model)
                            or (type(highlighted) == "number" and highlighted == reply.index)) then
                        snapshot.focusKey, snapshot.focusSource = key, "LocalHighlightedAnswer"
                    end
                    replyCount = replyCount + 1
                end
            end
            if controller and not snapshot.focusKey then snapshot.focusKey = "line" end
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
                    local row = button("action/" .. name, object, clean(ui.label(object)) or ui.translate(action[1], action[2]))
                    if row and controller then
                        -- Attack is the trade button held (ControllerHoldButtonStyle).
                        row.value = ui.promptValue(object, name == "AttackButton" or nil)
                    end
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
            -- Adding a bonus, opening the bonus list, a prompt coming up: each rebuilds this one
            -- roll. The cursor stays where it was and is said where it moved (graph-nav attach).
            snapshot.rebuildScope = snapshot.passiveScope
            -- Told in parts from the start, so a prompt the game shows a moment later is said
            -- alone and not with the whole line again (heard twice on 2026-12-07).
            local opening = result or header and (target and (header .. ". " .. ui.format("DialogueTarget", "Difficulty class %s", target)) or header)
            snapshot.passiveSpeech = opening and { key = result and token(result) or "setup", text = opening, parts = { opening } }
            -- The game's cursor never reaches the check and its difficulty class: a d-pad up
            -- at the first row under them says them (graph-nav).
            snapshot.padHead = "line"
            -- One bonus per party member: adding a second from the same member takes the first
            -- off, said as one swap (graph-nav).
            snapshot.swapStop, snapshot.swapFormat = "added", { "DialogueBonusSwapped", "%s swapped for %s" }
            local waiting = state == "WaitForStart" or state == "WaitForReRoll"
            -- While the dice roll the game parks its focus on rows that are no choice (heard
            -- 2026-12-03 as an unlisted BlinkHl item); only the result is said then.
            if controller and not waiting then snapshot.noGameFocus = true end
            if landmarks.DieHolder and not controller and waiting then
                button("roll", landmarks.DieHolder, ui.translate("h7bb9bbfbg5fc0g4728g9947g9a9e6c862e93", "Roll Dice"), "actions",
                    { mouseClick = true, hoverOnly = true })
            end
            -- The bonus area holds three kinds of row (ActiveRoll.xaml, ActiveRoll_c.xaml):
            --   modlist and the unnamed advantage list: the roll's own modifiers, which only inform;
            --   selectedboostmodlist: the bonuses added, which a press takes off again;
            --   boostmodlist, one per nearby party member: the bonuses that can be added.
            -- On the pad each party member is a ListBoxItem of BoostList holding its boostmodlist;
            -- the member is no row of its own (it was heard as one more "bonus"), and the game's
            -- focus on it stands for its first bonus. A bonus is keyed by its view-model, not its
            -- place, so the cursor stays on it when it moves from the available row to the added.
            local groups = { boostmodlist = "available", selectedboostmodlist = "added" }
            local portraitOf = {}
            if controller and landmarks.BoostList then
                walk(landmarks.BoostList, function(portrait)
                    if not class(portrait):match("ListBoxItem$") then return end
                    local first
                    walk(portrait, function(object)
                        if first then return true end
                        if object ~= portrait and class(object):match("ListBoxItem$") then first = object; return true end
                    end, 4000, 32)
                    if first then portraitOf[tostring(first)] = portrait end
                    return true
                end, 10000, 64)
            end
            -- Whose bonus it is: the bonus's Owner, else the party member its list belongs to.
            local function giver(object, list)
                local member = read(list, "DataContext")
                return ui.text(read(read(read(object, "DataContext"), "Owner"), "Name"))
                    or ui.text(read(read(member, "Owner"), "Name")) or ui.text(read(member, "Name"))
            end
            local modifierIndex, bonusIndex, keys = 0, 0, {}
            for _, list in ipairs(lists) do
                local name = read(list, "Name")
                if name ~= "DiceStyleList" and name ~= "BoostList" then
                    local group = groups[name] or "modifiers"
                    walk(list, function(object)
                        if not class(object):match("ListBoxItem$") then return end
                        local content = texts(object)
                        if group == "modifiers" then
                            modifierIndex = modifierIndex + 1
                            passive("modifier/" .. modifierIndex, content, "modifiers", object)
                            return true
                        end
                        bonusIndex = bonusIndex + 1
                        local owner = content and giver(object, list)
                        if owner and not content:find(owner, 1, true) then
                            content = ui.format("DialogueBonusFrom", "%s, from %s", content, owner)
                        end
                        local dataContext = read(object, "DataContext")
                        local key = "bonus/" .. (dataContext and token(dataContext) or bonusIndex)
                        if keys[key] then key = key .. "/" .. bonusIndex end
                        keys[key] = true
                        -- Both templates put the action on their first Grid.
                        local press
                        for _, child in ipairs(ui.children(object)) do
                            if class(child):match("Grid$") then press = child; break end
                        end
                        if press and not ready then
                            -- On the pad the game's FocusedElement is the row itself.
                            local row = button(key, press, content, group,
                                { mousePress = true, hoverOnly = true, tooltipControl = press,
                                  container = controller and object or nil,
                                  hover = controller and portraitOf[tostring(object)] or nil })
                            if row and (read(object, "IsEnabled") == false
                                or read(dataContext, "IsDisabled") == true) then
                                row.enabled, bindings[row.key].enabled = false, false
                                signature[#signature + 1] = token(row.key) .. "disabled"
                            end
                        else passive(key, content, group, object) end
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
            if controller then
                -- ActiveRoll_c's prompts, each with the pad button the game binds to it. Roll is
                -- live only while the game waits for it; Continue after a failure is the unnamed
                -- button inside ContinueBtn.
                local prompts = {
                    rollTheDiceBtn = { "h7bb9bbfbg5fc0g4728g9947g9a9e6c862e93", "Roll Dice" },
                    ReRollBtn = { "h62c407a0g5c70g4d88g8510gecdb08a44236", "Roll again" },
                    TryAgainBtn = { "h0ab67992g5f7cg4402gbd1dg07ea74fa5309", "Try again" },
                    ContinueButton = { "h560d086ag3144g4595g9129ge69f0383a226", "Continue" },
                    CloseUIBtn = { "hff1685e4g3845g4846g99bfg219ae73ce55d", "Close" },
                    HideListBtn = { "hff1685e4g3845g4846g99bfg219ae73ce55d", "Close" },
                }
                local failContinue
                if landmarks.ContinueBtn then
                    walk(landmarks.ContinueBtn, function(object)
                        if class(object):match("LSButton$") then failContinue = tostring(object); return true end
                    end, 400, 24)
                end
                for _, object in ipairs(buttons) do
                    local name, fail = read(object, "Name"), tostring(object) == failContinue
                    local prompt = fail and prompts.ContinueButton or prompts[name]
                    if prompt and (name ~= "rollTheDiceBtn" or read(object, "IsEnabled") ~= false) then
                        local key = "action/" .. (fail and "ContinueBtn" or name)
                        local row = button(key, object, clean(ui.label(object)) or ui.translate(prompt[1], prompt[2]), "actions")
                        if row then row.value = ui.promptValue(object) end
                        -- Nobody arrows to a prompt the game shows: say the live ones with the
                        -- phase they belong to. The game shows Roll Dice a moment after the
                        -- difficulty class, so the speech is told in parts and a later prompt
                        -- is said alone (graph-nav attach).
                        local speech = snapshot.passiveSpeech
                        if row and row.enabled and row.value and speech then
                            local line = ui.promptLine(row.label, row.value)
                            speech.parts = speech.parts or { speech.text }
                            speech.parts[#speech.parts + 1] = line
                            speech.text = speech.text .. ". " .. line
                            speech.key = speech.key .. token(line)
                        end
                    end
                end
            end
            snapshot.initialKey = "check"
        end
        if #snapshot.entries == 0 then return nil, "empty dialogue screen" end
        -- A graph stop is one contiguous group. Dice actions are discovered
        -- before and after the modifiers, so group them before building.
        local rank = { line = 1, replies = 2, modifiers = 3, added = 4, available = 5, history = 1, book = 1, actions = 6 }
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
