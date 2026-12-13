-- Passive announcements, read from what the game shows on screen, so the game's own settings
-- decide (subtitles off means no subtitle is spoken, as none is seen):
--   Notifications (Notification.xaml, x:Name NotificationWidget; Notification_c.xaml on the pad)
--     Notifications   the banner (quest updates, items, experience, warnings); its DataContext
--                     is CurrentPlayer.UIData.Notification, and the view model keeps the last one
--                     after the banner is gone, so the visible rendered text is what is read.
--     SideTutorials   the hint cards beside the minimap (NotificationLib SideTutorialsStyle).
--   Overheads (OverheadInfo.xaml and OverheadInfo_c.xaml, ls:DCOverheads)
--     InnerDialogSubtitle   the ambient subtitle above the hotbar: "Speaker: " (CurrentSpeaker)
--                           and CurrentSubtitle, faded in and out by Opacity.
--     CurrentPlayer.Overheads   one ContentPresenter per character, collapsed while off screen:
--                           Dialogues (barks), Messages (status), Damages (TextBlock TextContent,
--                           ls:OverheadMessage Text, faded by TextOpacity), the targeting text
--                           (EntityOverheads.Target.Text) and PassiveRolls (OverheadPassives.xaml:
--                           ResultText and "(SourceName)", the outcome only as an icon). The
--                           death saving throw overhead is icons only.
-- One exception to reading what is seen: talk follows the game's Subtitles option
-- (CurrentPlayer.UIOptions.ShowSubtitles). The game applies that option to the dialogue window
-- alone (DialogueTemplates.xaml) and keeps drawing chatter overhead with it off. Talk is the
-- ambient subtitle and the overhead lines whose ls:OverheadMessage Type is Dialogue (the party)
-- or DialogueNPC (everyone else; the enum's other values are Status, Experience,
-- ExperienceOverflow and Default); status messages, damage, rolls and banners are read either
-- way. The game does not mark which lines are voiced; those left unsaid are logged with their type.
-- Nothing here takes input. A text is spoken when it appears and forgotten when it goes, so
-- the same text shown again later is spoken again. A line the dialogue window shows is left to
-- the dialogue reader. Widgets are found by ContextName, as the graph host finds them, so the
-- controller twins are read as well; their regions carry the same names.
local M = {}
M.INTERVAL = 250
M.WIDGET = "Notifications"
M.REGIONS = { Notifications = true, SideTutorials = true }
M.OVERHEADS = "Overheads"
M.SUBTITLE = "InnerDialogSubtitle"
M.WATCHED = { Notifications = true, Overheads = true, Dialogue = true }
-- Banners of what the combat module already says from the game's own turn state, with more in
-- it (a11y-combat: whose turn, actions and movement; the fight beginning). Read here as well,
-- each turn was heard twice, "Your turn. Lae'zel" beside "Your turn, Lae'zel, action..."
-- (2026-12-04). Known by the banner's type (NotificationLib.xaml, Notification.TemplateSwitcher),
-- the same in every language.
M.SAID_ELSEWHERE = { CombatTurn = true, CombatStarted = true }
M.TALK = { Dialogue = true, DialogueNPC = true }
-- Overhead lines said from the game's log instead (a11y-combat collapseXp): the experience number
-- is drawn over a character only while it is on screen, the log line always comes (2026-12-13).
M.OVERHEAD_ELSEWHERE = { Experience = true }

function M.new(host)
    local N = { shown = {}, lastScan = -math.huge, unsaid = {} }
    local function clean(value)
        if not value then return nil end
        value = value:gsub("<[Bb][Rr]%s*/?>", ". "):gsub("<[^<>]->", "")
            :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return value ~= "" and not value:find("%[%d+%]") and value or nil
    end
    local function path(ui, object, dotted)
        for part in dotted:gmatch("[^.]+") do
            if not object then return nil end
            object = ui.read(object, part)
        end
        return object
    end
    -- The Type of the view model behind an object, without its enum prefix.
    local function typeOf(ui, object)
        local data = ui.read(object, "DataContext")
        local kind = data and ui.read(data, "Type")
        return kind ~= nil and (tostring(kind):match("([%w_]+)$") or "") or nil
    end
    local function saidElsewhere(ui, object)
        return M.SAID_ELSEWHERE[typeOf(ui, object) or ""] == true
    end
    local function textsIn(ui, object, out, banners)
        ui.walk(object, function(child)
            if banners and saidElsewhere(ui, child) then return true end
            if ui.class(child):match("TextBlock$") then
                local value = clean(ui.renderedText(child))
                if value then out[#out + 1] = value end
                return true
            end
        end, 4000, 48)
    end
    -- Everything visible over the characters on screen: barks, status messages, damage
    -- numbers, the targeting text and passive rolls. A finished passive roll's own text says its
    -- outcome: the game keeps its result texts side by side, "Saved!", "Save Failed!", "[1]
    -- Successful", "[1] Failed" and "Initiative: [1]", which has none. Until 2026-12-10 a word of
    -- ours followed from the view model, and "Saving throw succeeded!. (Spread Infestation).
    -- Success" said the outcome twice.
    -- Parts joined as sentences, a part's own "!" kept without a full stop after it.
    local sentences = host.sentences or function(parts) return table.concat(parts, ". ") end
    -- Whose overhead a roll is on: the roll shows over the character who rolls, and a sighted
    -- player sees whom; heard without it, five "Initiative: 6. Success" at a fight's start and
    -- "Armor of Agathys. Saving throw succeeded!" with no name (2026-12-09). Each character's
    -- overheads are one ls:LocalPlayerEntityOverheads (OverheadInfo.xaml, the presenter that
    -- holds EntityOverheads), whose only fields are EntityOverheads and IsOnScreen (the game's
    -- reflection strings). The character is the ls.EntityOverheads' TargetObject, the one the
    -- page itself asks whether it is in a fight (TargetObject.Combat); its name is read as the
    -- turn order reads a combatant's, by Name or else its EntityUUID. Until 2026-12-10 the
    -- presenter itself was asked, and seven sessions said every roll without a name.
    local OWNER_FIELDS = { "Name", "DisplayName", "EntityUUID", "Entity", "EntityHandle" }
    local function ownerOf(ui, data)
        local overheads = ui.read(data, "EntityOverheads")
        local character = overheads and ui.read(overheads, "TargetObject")
        if character == nil then return nil end
        for _, field in ipairs(OWNER_FIELDS) do
            local value = ui.read(character, field)
            local name
            if type(value) == "string" and not value:find("^%x+%-%x+%-") then name = ui.text(value)
            elseif value ~= nil and type(value) ~= "boolean" and type(value) ~= "number" then name = host.nameOf and host.nameOf(value) end
            if name and name ~= "" then
                if not N.ownerField then N.ownerField = field; host.log("[notices] a roll's character is read from " .. tostring(ui.class(character)) .. "." .. field) end
                return name
            end
        end
        if not N.ownerUnread then
            N.ownerUnread = true
            host.log("[notices] a roll's character is unread; tried " .. table.concat(OWNER_FIELDS, ", ") .. " on " .. tostring(ui.class(character)))
        end
    end
    local function overheads(ui, widget, out, subtitles, unsaid)
        local owner
        ui.walk(widget, function(object)
            local kind = ui.class(object)
            if kind:match("ContentPresenter$") then
                local data = ui.read(object, "DataContext")
                if data and ui.read(data, "EntityOverheads") ~= nil then owner = ownerOf(ui, data) end
            end
            local said = kind:match("ContentPresenter$") and typeOf(ui, object)
            local talk = ui.read(object, "Name") == M.SUBTITLE and "subtitle" or M.TALK[said or ""] and said
            if talk and not subtitles then
                local words = {}
                textsIn(ui, object, words)
                for _, value in ipairs(words) do unsaid[value] = talk end
                return true
            end
            if talk == "subtitle" then textsIn(ui, object, out); return true end
            if said and M.OVERHEAD_ELSEWHERE[said] then return true end
            if kind:match("ContentPresenter$") then
                local roll = ui.read(object, "DataContext")
                local finished = roll and ui.read(roll, "Finished")
                if finished ~= nil and ui.read(roll, "Successful") ~= nil then
                    if finished ~= true then return true end
                    local words = { owner }
                    textsIn(ui, object, words)
                    if #words > 0 then out[#out + 1] = sentences(words) end
                    return true
                end
            end
            if kind:match("TextBlock$") then
                local value = clean(ui.renderedText(object))
                if value then out[#out + 1] = value end
                return true
            end
        end, 12000, 64)
    end
    local function scan(ui)
        local root = host.root()
        local widgets, texts, unsaid = {}, {}, {}
        if not root then return texts, unsaid end
        ui.walk(root, function(object)
            if ui.class(object):match("UIWidget$") then
                local name = ui.text(ui.read(object, "ContextName")) or ui.text(ui.read(object, "Name"))
                if name and M.WATCHED[name] then widgets[name] = object end
                return true
            end
        end, 256, 16)
        local overhead = widgets[M.OVERHEADS]
        if overhead then
            -- Unreadable counts as on: better a bark too many than a warning shout lost.
            local subtitles = path(ui, ui.read(overhead, "DataContext"), "CurrentPlayer.UIOptions.ShowSubtitles")
            if subtitles == nil and not N.optionUnread then
                N.optionUnread = true
                host.log("[notices] the Subtitles option is unreadable; talk overhead is read")
            end
            overheads(ui, overhead, texts, subtitles ~= false, unsaid)
        end
        local dialogue = widgets.Dialogue and ui.read(widgets.Dialogue, "DataContext")
        local body = dialogue and clean(ui.text(path(ui, dialogue,
            "CurrentPlayer.SelectedCharacter.PlayerCharacterProperties.ActiveDialogue.BodyText")))
        if body then
            local kept = {}
            for _, value in ipairs(texts) do
                if not value:find(body, 1, true) then kept[#kept + 1] = value end
            end
            texts = kept
        end
        local widget = widgets[M.WIDGET]
        if widget then
            ui.walk(widget, function(object)
                if not M.REGIONS[ui.read(object, "Name")] then return end
                textsIn(ui, object, texts, true)
                return true
            end, 4000, 48)
        end
        return texts, unsaid
    end
    function N.tick()
        local now = host.time()
        if now - N.lastScan < M.INTERVAL then return end
        N.lastScan = now
        if not host.available() then N.shown = {}; N.unsaid = {}; return end
        local ok, texts, unsaid = pcall(scan, host.ui())
        if not ok then host.log(texts); return end
        -- Each line left unsaid is logged once while it shows, with how it was known as talk.
        for value, how in pairs(unsaid) do
            if not N.unsaid[value] then host.log("[notices] subtitles off, unsaid (" .. how .. "): " .. value) end
        end
        N.unsaid = unsaid
        -- A bark that repeats the subtitle beside it is said once, with the speaker.
        local present, fresh = {}, {}
        for _, value in ipairs(texts) do
            if not present[value] then
                present[value] = true
                local repeated = false
                for _, said in ipairs(fresh) do
                    if said:find(value, 1, true) then repeated = true; break end
                end
                if not N.shown[value] and not repeated then fresh[#fresh + 1] = value end
            end
        end
        N.shown = present
        if #fresh > 0 then host.speak(sentences(fresh), false) end
    end
    return N
end

local instance, subscription
function M.start()
    if subscription or not Ext.Graph or not _G.GraphHost then return false end
    local H = _G.GraphHost
    instance = M.new({
        ui = H.ui, speak = H.speak, log = H.log, time = H.time, sentences = H.sentences,
        -- A character's name from an entity or its UUID.
        nameOf = function(value)
            local ok, name = pcall(function()
                local entity = type(value) == "string" and value:find("^%x+%-%x+%-") and Ext.Entity.Get(value) or value
                if type(entity) == "string" then return nil end
                return entity and _G.Nav and _G.Nav.nameOf(entity)
            end)
            return ok and name or nil
        end,
        root = function() return Ext.Graph.GetRoot() end,
        available = function() return Ext.Graph.IsAvailable() end,
    })
    subscription = Ext.Events.Tick:Subscribe(function() instance.tick() end)
    return true
end
function M.running() return subscription ~= nil end
function M.stop()
    if subscription then Ext.Events.Tick:Unsubscribe(subscription); subscription = nil end
    instance = nil
end
return M
