-- BG3 screen adapter. No Noesis object survives a snapshot or action call.
-- Property names and actions come from MainMenu*.xaml and OptionTemplates*.xaml.
local H = {}
local SETTINGS = {
    GameOptions = true, ControllerOptions = true, VideoOptions = true,
    AudioOptions = true, InterfaceOptions = true, AccessibilityOptions = true, KeybindingOptions = true,
    Options_c = true,
    -- The first start's content choice (SensitiveSettings.xaml): an Options list in the
    -- options pages' OptionStyle, its explanation above it and NextButton (Continue). Its
    -- ContextName is FirstTimeSetup, and a widget is known by its ContextName first.
    FirstTimeSetup = true,
}
-- Options pages with their own header (the page's handle) and lines of text to read first.
local SETTINGS_PAGES = {
    FirstTimeSetup = { title = "ha1984b50g30d8g4260ga883g62741ba046fc", fallback = "Explicit Content" },
}
local MENUS = { MainMenu = true, MainMenu_c = true, GameMenu = true }
local NEW_GAME = { DMSettings = true, DMSettingsMoreInfo = true }
-- CharacterLevelUp: the keyboard level-up, built from the same CCLib_k parts.
local CHARACTER = { CharacterCreation = true, CharacterCreation_c = true, CharacterLevelUp = true }
local DIALOGUE = { Dialogue = true, Dialogue_c = true, DialogueHistory = true,
    DialogueHistory_c = true, ActiveRoll = true, ActiveRoll_c = true, RestPanel_c = true,
    Book = true, Book_c = true }
local function tutorialWidget(name) return _G.TutorialGraph and _G.TutorialGraph.WIDGETS[name] or false end
local function savesWidget(name) return _G.SaveGraph and _G.SaveGraph.WIDGETS[name] or false end
-- The combat HUD is a mod screen over the always-present HotBar: only while opened with Tab.
-- On the pad, the action radial (ContextName HotBar too) is a followed twin.
local combatWidget -- needs followedBy, defined with it below
-- The reaction prompt stays in the tree; it is a screen only while the game asks.
local reactionPresent -- defined with the adapters below
local function reactionWidget(name) return _G.ReactionGraph and _G.ReactionGraph.WIDGETS[name] or false end
-- Trade, camp, map and the other model-read panels (a11y-graph-panels.lua).
local panelFor -- defined with the adapters below
local tutorialPresent -- defined with the adapters below
local worldMenuClosed -- defined with the adapters below
local journalWidget -- needs read, defined with it below
local inventoryWidget -- needs read, defined with it below
local lootWidget -- needs read, defined with it below
local ACCOUNT_BUTTONS = { LarianAccountBtn = true, AccountManagementBtn = true }
local MENU_TEXT = {
    LogInTxt = "account", CreateAccountTxt = "account",
    LegalLine = "information", VersionString = "information", UserFeedback = "information",
}
local MENU_PRIMARY = {
    ContinueButton = true, NewGameButton = true, OpenProfileSelectButton = true,
    NewGameButton_NoProfile = true,
}
local MENU_WARNINGS = {
    SettingsHaveUnofficialModWarning = "button/NewGameButton",
    SavegameHasUnofficialModWarning = "button/ContinueButton",
    -- MainMenu_c.xaml has no warning grids: its warning icons are shown by triggers instead.
    SettingsHaveUnofficialModWarningImage = "button/NewGameButton",
    SettingsHaveUnofficialModWarningImage2 = "button/NewGameSingleButton",
    SavegameHasUnofficialModWarningImage = "button/ContinueButton",
}
-- The controller twins rename a few buttons; both twins share the keyboard's key and cursor.
local TWIN_NAMES = {
    MainMenu = { QuitButton = "QuitGameButton" },
    GameMenu = { SaveButton = "SaveGameButton", LoadButton = "LoadGameButton",
        CurrentGameSettings = "CurrentGameSettingsButton" },
}
-- Controller prompts (ControllerButtonHint buttons, captioned by Tag): the game presses them by
-- their input event, and its focus never lands on them. They are read-only entries with their
-- pad button. Held ones (ControllerHoldButtonStyle) carry their event on the glyph only, as does
-- GameMenu_c's unnamed Resume prompt. A prompt with no x:Name is keyed by its CommandParameter.
local PROMPTS = {
    SelectButton = "actions", SignUpButton = "account", OpenAccountManagementButton = "account",
    SplitScreenKickButton = "actions", SelectPrompt = "actions", QuickSave = "actions", QuickLoad = "actions",
    OpenFriends = "multiplayer", RestoreToDefaultButton = "actions", PrevTabBtn = "actions", NextTabBtn = "actions",
    NextButton = "actions", -- SensitiveSettings_c.xaml's Continue
}
local PROMPT_EVENT = { QuickLoad = "UIMessageBoxX", RestoreToDefaultButton = "UICreate",
    SplitScreenKickButton = "UIKickPlayer", ["command/CloseGameMenuWidget"] = "UICancel" }
local PROMPT_HOLD = { QuickLoad = true, RestoreToDefaultButton = true, SplitScreenKickButton = true }
-- ControllerOptions_c.xaml: a read-only diagram of what each pad button does. Each list item's
-- DataContext is one of these model properties, its text the binding's Functionality. The game's
-- own names where it has them (the D-pad and the sticks); the face buttons by their prompt event.
local PAD_BINDING_LISTS = { LeftBindings = true, LeftBindingsPS5 = true, RightBindings = true, RightBindingsSwitch = true }
local PAD_BINDINGS = {
    ButtonBack = { key = "PadView", fallback = "View button" },
    LeftTrigger = { key = "PadLeftTrigger", fallback = "Left trigger" },
    LeftBumper = { key = "PadLeftBumper", fallback = "Left bumper" },
    LeftStick = { key = "hd0f7db42gc41fg4bc6g8b51gee80361ac6d4", fallback = "Left Stick" },
    DPadUp = { key = "ha755dcbagd81ag4c6bg8d42gf0d1adcd4654", fallback = "D-pad Up" },
    DPadLeft = { key = "hb5eda3d1g2411g4e6cgbea8g05f956cf7cc4", fallback = "D-pad Left" },
    DPadDown = { key = "hce3dae4ega46cg4228ga2b5ge7e28707a870", fallback = "D-pad Down" },
    DPadRight = { key = "h9e46d015g118bg4e9dgb762g5070150c2852", fallback = "D-pad Right" },
    ButtonStart = { key = "PadMenu", fallback = "Menu button" },
    RightTrigger = { key = "PadRightTrigger", fallback = "Right trigger" },
    RightBumper = { key = "PadRightBumper", fallback = "Right bumper" },
    ButtonY = { event = "UIMessageBoxY" }, ButtonB = { event = "UICancel" },
    ButtonA = { event = "UIAccept" }, ButtonX = { event = "UIMessageBoxX" },
    RightStick = { key = "h8fd16343geaf9g4277gbf8cg6ebcc35905b0", fallback = "Right Stick" },
}
local TABS = {
    gameplayButton = true, keybindingButton = true, controllerButton = true,
    videoButton = true, audioButton = true, interfaceButton = true,
    accessibilityButton = true,
}
local PASSIVE = {
    ContentRoot = true, Notification = true, Notification_c = true,
    ModDownloadingWidget = true, MouseCursor = true, Cursor = true,
}
local function api() return Ext.Graph end
-- Memoize only during one inspection. Never reuse UI reads across actions or
-- ticks: Noesis can recycle the same control for another model.
local inspectionCache
local function read(object, name)
    if type(object) ~= "userdata" and type(object) ~= "table" then return nil end
    local kind = tostring(object.Type or "")
    -- These reflected types are unsupported by Graph.Read. Labels are rendered
    -- in the visual tree; MessageBox toggles have a readable model binding.
    if name == "Content" and (kind == "ls.LSButton" or kind == "ls.LSToggleButton") then return nil end
    local cached = inspectionCache and inspectionCache.properties[object]
    if cached and cached[name] then return cached[name][1] end
    local found, value = api().Read(object, name)
    if not found then value = nil end
    if value == nil and name == "DataContext" then
        -- Live 2026-11-27 (game 4.76.31.656): a DataTemplate's root (AbilityRoot,
        -- the skill checkBox) reads no DataContext of its own; its TemplatedParent,
        -- the ContentPresenter of the item, carries the inherited view model.
        local owner = object
        for _ = 1, 3 do
            local ok, foundParent, parent = pcall(api().Read, owner, "TemplatedParent")
            if not ok or not foundParent or parent == nil then break end
            owner = parent
            local okContext, foundContext, context = pcall(api().Read, owner, "DataContext")
            if okContext and foundContext and context ~= nil then value = context; break end
        end
    end
    if inspectionCache then
        cached = cached or {}; inspectionCache.properties[object] = cached
        cached[name] = { value }
    end
    return value
end
-- A localization handle, as the game stores a name it has not rendered. Larian's own are
-- "h" + 8 hex + "g" + 4 + "g" + 4 + "g" + 4 + "g" + 12; mods make their own shapes of hex and
-- g ("he49c8d7b6c5c4288b3e0ab938aaa92d3be73", "h34aaa6ab55ac49d38f3b1d093710e717g997": a
-- class mod's skills were read out as these, issue #45, 2026-12-13). A stats DisplayName
-- may carry ";<version>".
local function isHandle(s)
    if type(s) ~= "string" then return false end
    local h = s:match("^(h[%xg]+);?%d*$")
    return h ~= nil and #h >= 24 and #h <= 48
end
local function text(value)
    if type(value) ~= "string" or value == "" then return nil end
    if value:match("^%s*%[ForceUpdate%]%s*$") then return nil end
    -- Runtime localization handles need their arguments to produce display text.
    if value:match("^ResStr_") or value:match("^ls::") then return nil end
    if isHandle(value) then
        local translated = Ext.Loca.GetTranslatedString(value)
        if translated == nil or translated == "" or translated == value then return nil end
        return translated
    end
    return value
end
-- A character's name from its interface model (ls:Character). The origin companions' Name is
-- a ResStr_ reference that no lookup translates (heard 2026-12-04: the party line said "14/14"
-- for Gale, while the summoned cat, plainly named, was read); the entity behind EntityUUID is
-- named the way the world scanner names it.
local function characterName(model)
    local name = model and text(read(model, "Name"))
    if name then return name end
    local uuid = model and read(model, "EntityUUID")
    local nav = _G.Nav
    if not uuid or not (nav and nav.nameOf and Ext.Entity and Ext.Entity.Get) then return nil end
    local ok, entity = pcall(Ext.Entity.Get, tostring(uuid))
    local found, named = pcall(nav.nameOf, ok and entity or nil)
    return found and text(named) or nil
end
local function visible(object)
    if read(object, "IsVisible") == false then return false end
    if read(object, "Opacity") == 0 then return false end
    local visibility = read(object, "Visibility")
    return visibility ~= "Collapsed" and visibility ~= "Hidden"
end
local function renderedText(object)
    return _G.TooltipSource.renderedText({ read = read, text = text, visible = visible }, object)
end
local function class(object) return tostring(object.Type or "") end
-- Glossary links (<LSTag>): the game's own handles and stats, see a11y-glossary.lua.
local function handleText(handle)
    if type(handle) ~= "string" then return nil end
    return text((handle:gsub(";%d+$", "")))
end
local glossaryEnv = {
    terms = _G.GlossaryData and _G.GlossaryData.terms,
    translate = handleText,
    stat = function(name)
        local ok, stat = pcall(function() return Ext.Stats.Get(name) end)
        if not ok or not stat then return nil end
        local function field(key)
            local okField, value = pcall(function() return stat[key] end)
            return okField and type(value) == "string" and value or nil
        end
        return { DisplayName = field("DisplayName"), Description = field("Description") }
    end,
    pages = _G.Tooltips,
}
local function glossaryTerm(tag, kind)
    return _G.Glossary ~= nil and _G.Glossary.resolvable(glossaryEnv, tag, kind)
end
if _G.Tooltips and _G.Glossary then
    _G.Tooltips.links = function(raw)
        local out = {}
        for _, ref in ipairs(_G.Glossary.tags(raw, _G.Tooltips.clean)) do
            if glossaryTerm(ref.target.tag, ref.target.tagType) then out[#out + 1] = ref end
        end
        return out
    end
end
-- Controller twins the graph follows: the game drives them and the graph reads where its focus
-- is. The screen on display decides, not the device flag: Escape or a letter switches the
-- game's layout without switching IsKeyboardMode. Most twins share their ContextName, so the
-- root's x:Name tells them apart. Each adapter declares its twins in M.CONTROLLER; the menu
-- and settings recipe below declares its own in HOST_CONTROLLER: MainMenu_c.xaml, GameMenu_c.xaml,
-- and the options pages, whose controller roots are all named Options_c. A controller-only screen
-- can keep a plain x:Name (Active Search is ActiveSearch), so the declaration is what counts. A
-- number there ranks a twin that opens over another followed screen (the split over a bag).
-- A string is an element only the twin has, where both pages keep one x:Name: the first start's
-- content choice (SensitiveSettings_c.xaml, its contentRoot).
local HOST_CONTROLLER = { MainMenu_c = true, GameMenu_c = true, Options_c = true, SensitiveSettings = "contentRoot" }
local FOLLOWERS = { "SaveGraph", "NewGameGraph", "DialogueGraph", "TutorialGraph", "LootGraph",
    "JournalGraph", "InventoryGraph", "CharacterGraph", "CombatGraph", "PanelsGraph", "ReactionGraph" }
-- One answer per widget per scan: the rank, the overlay check and the adapters all ask, and a
-- string claim walks part of the tree. widgets() starts a fresh cache with each scan.
local followCache = setmetatable({}, { __mode = "k" })
local claimant
local function followedBy(widget)
    local cached = followCache[widget]
    if cached == nil then cached = claimant(widget) or false; followCache[widget] = cached end
    return cached or nil
end
claimant = function(widget)
    local name = read(widget.object, "Name")
    if type(name) ~= "string" then return nil end
    if H.twinClaim(HOST_CONTROLLER, widget.object) then return "host" end
    for _, global in ipairs(FOLLOWERS) do
        local adapter = _G[global]
        if adapter and adapter.CONTROLLER and H.twinClaim(adapter.CONTROLLER, widget.object) then return global end
    end
end
-- The world object's menu is the game's on the pad, which moves along its rows; on the
-- keyboard the game gives it no keys, so it is read as a keyboard screen there.
local function followedTwin(widget)
    if widget.name == "WorldContextMenu" and api().IsKeyboardMode() then return false end
    return followedBy(widget) ~= nil
end
-- CharacterFullRespec_c keeps a ContextName of its own, which the keyboard page's generic
-- panel answers to; on the pad it is built from creation's parts and read as creation is.
local function characterTwin(widget)
    return not CHARACTER[widget.name] and followedBy(widget) == "CharacterGraph"
end
combatWidget = function(widget)
    return _G.CombatGraph ~= nil and (_G.CombatGraph.keyboard(widget) or followedBy(widget) == "CombatGraph")
end
local function followRank(widget)
    local global = followedBy(widget)
    local value = global and global ~= "host" and _G[global].CONTROLLER[read(widget.object, "Name")]
    return type(value) == "number" and value or nil
end
-- Which pad button raises the interface events the prompts carry, from the game's default
-- controller bindings (Engine.pak PlayerProfiles/Eoc/controller_1.json). Face buttons by their
-- letter; the rest by the controller-options names above.
local EVENT_BUTTON = {
    UIAccept = "A", UICancel = "B", UIMessageBoxA = "A", UIMessageBoxB = "B",
    UIMessageBoxX = "X", UIMessageBoxY = "Y", UIDelete = "Y",
    ContextMenu = "X", UIAddClass = "X", UIAddPoints = "X", UICallAllies = "X", UICreate = "X", UIEditTextBox = "X",
    UIRefresh = "X", UIMapAddCustomMarker = "X", UIMapRemoveCustomMarker = "X",
    UICreateLobby = "Y", UIEndTurn = "Y", UIInvite = "Y", UIMapToggleWaypoints = "Y",
    UIRemovePoints = "Y", UIRequestTrade = "Y", UITakeAll = "Y", UIToggleCharacterOverview = "Y",
    UIMapShowInJournal = "A", UIRename = "A", UISkipDialog = "A", UICancelEndTurn = "B",
    UITabPrev = "LeftBumper", UITabNext = "RightBumper", UIStartPoll = "RightBumper",
    UIPinTooltip = "ButtonBack", UISwitchMode = "ButtonBack", UIRenameLobby = "ButtonBack",
    UITogglePhotoPreview = "LeftTrigger", UIPhotoModeTakePicture = "RightTrigger",
    UIFilter = "LeftStickPress", UISort = "LeftStickPress", UIKickPlayer = "LeftStickPress",
    UIDirectConnect = "LeftStickPress", UIMapReset = "LeftStickPress", UITogglePhotoMode = "LeftStickPress",
    UIShowInfo = "RightStickPress", UICompareItems = "RightStickPress", UIMarkWares = "RightStickPress",
    UIMutePlayer = "RightStickPress", UIEnterCode = "RightStickPress", UITradeBalance = "RightStickPress",
    UITogglePhotoModeSecondary = "RightStickPress",
}
local STICK_PRESS = {
    LeftStickPress = { key = "PadLeftStickPress", fallback = "Left stick press" },
    RightStickPress = { key = "PadRightStickPress", fallback = "Right stick press" },
}
-- The pad button that raises a controller prompt's input event.
local function padButton(event)
    if event == nil then return nil end
    local button = EVENT_BUTTON[tostring(event)]
    if not button then return nil end
    local named = PAD_BINDINGS[button] or STICK_PRESS[button]
    if not named then return button end
    return H.translate(named.key, named.fallback)
end
-- What a prompt the pad presses reads as: the button its event raises, "hold" first for a held
-- prompt. held: the held prompt's event, true when it holds its own BoundEvent, nil for a tap.
-- fallback: the event of a prompt that carries none.
function H.promptValue(object, held, fallback)
    local event = type(held) == "string" and held or read(object, "BoundEvent") or fallback
    local pad = padButton(event)
    if pad and held then pad = H.format("PadHold", "hold %s", pad) end
    return pad
end
-- A prompt as a box read whole says it: its caption, then its button when it has one.
function H.promptLine(label, value)
    if value == nil then return label end
    return H.format("PadPrompt", "%s, %s", label, tostring(value))
end
-- The controller journal shares the ContextName: the keyboard page, or a twin the journal follows.
journalWidget = function(widget)
    return _G.JournalGraph ~= nil and (_G.JournalGraph.keyboard(widget, read) or followedBy(widget) == "JournalGraph")
end
-- The controller container shares the ContextName; Pickpocket_c is followed by the loot adapter too.
lootWidget = function(widget)
    return _G.LootGraph ~= nil and (_G.LootGraph.WIDGETS[widget.name] == true or followedBy(widget) == "LootGraph")
end
-- The character panel (ContextName Alchemy) is matched by its keyboard x:Name too.
inventoryWidget = function(widget)
    return _G.InventoryGraph ~= nil and (_G.InventoryGraph.keyboard(widget, read) or followedBy(widget) == "InventoryGraph")
end
-- A DockPanel draws its children where they are docked, not in the order it lists them: the
-- ones docked to the top or left in order, then the last child filling the rest, then the ones
-- docked to the bottom or right, the first of them outermost. Listed order put the appearance
-- tabs' colour buttons, docked below the style grid, before it (2026-12-11). The dock is read
-- through the panel as the grid's row and column are (Ext.Graph.ReadAttached); a value the
-- layer does not know is recorded once and leaves the listed order.
local DOCK_AFTER = { Left = false, Top = false, Right = true, Bottom = true, [0] = false, [1] = false, [2] = true, [3] = true }
local dockGapNoted
local function readingOrder(panel, list)
    if #list < 2 or not class(panel):match("DockPanel$") then return list end
    local attached = api().ReadAttached
    if not attached then return list end
    local fill = read(panel, "LastChildFill") ~= false and list[#list] or nil
    local before, after = {}, {}
    for _, child in ipairs(list) do
        if child ~= fill then
            local ok, found, dock = pcall(attached, child, panel, "Dock")
            local later = ok and found and DOCK_AFTER[dock]
            if ok and found and later == nil and not dockGapNoted and H.recordGap then
                dockGapNoted = true
                H.recordGap("dock unread: " .. class(child) .. " in " .. class(panel), tostring(dock))
            end
            if later then table.insert(after, 1, child) else before[#before + 1] = child end
        end
    end
    if #after == 0 then return list end
    before[#before + 1] = fill
    for _, child in ipairs(after) do before[#before + 1] = child end
    return before
end
local function children(object)
    if inspectionCache and inspectionCache.children[object] then return inspectionCache.children[object] end
    local out, seen = {}, {}
    -- A screen being closed can hand over an object that is no longer a visual (live
    -- 2026-11-30, closing the journal: "Trying to get visual child count of type
    -- BaseObject?"). It has no children to read; the next snapshot sees the screen gone.
    local ok, list = pcall(api().Children, object)
    if not ok then return out end
    for _, child in ipairs(list) do
        if child and not seen[tostring(child)] then
            seen[tostring(child)] = true
            out[#out + 1] = child
        end
    end
    out = readingOrder(object, out)
    if inspectionCache then inspectionCache.children[object] = out end
    return out
end
-- The nearest element above `object`, below the screen's `root`, that `accept` takes, one step
-- at a time up the visual tree (Graph.Parent). Nothing on an extender without Graph.Parent, and
-- nothing from an object that is no visual (a Run inside a TextBlock).
local function above(object, root, accept)
    local parent = api().Parent
    if not parent or not object then return nil end
    local stop, current = tostring(root), object
    for _ = 1, 16 do
        local ok, up = pcall(parent, current)
        if not ok or not up or tostring(up) == stop then return nil end
        if accept(up) then return up end
        current = up
    end
end
-- A rendered card's lines, as the reader opens them (TooltipSource.capture): what a row says
-- and what Back opens are then one text, never a second walk that splits it otherwise.
local function documentLines(object)
    local source = _G.TooltipSource.new({ read = read, text = text, visible = visible, children = children }, _G.Tooltips)
    local page = object and source.capture(object, "", nil, true)
    local out = {}
    for _, line in ipairs(page and page.lines or {}) do out[#out + 1] = line.text end
    return out
end
-- Parts joined as sentences, without doubling the punctuation a part already ends with; empty
-- parts are skipped. The ellipsis is matched as its three bytes: inside a byte class its 0x80 and
-- 0xA6 would also take the last byte of a Russian "р" or "Ц" for punctuation.
local function endsSentence(s) return s:find("[%.!?:]$") ~= nil or s:sub(-3) == "…" end
function H.sentences(parts)
    local out, last = nil, 0
    -- A part may be nil; the extender's Lua has no table.maxn, so find the last index.
    for i in pairs(parts) do if type(i) == "number" and i > last then last = i end end
    for i = 1, last do
        local part = parts[i]
        if type(part) == "string" and part ~= "" then
            out = out and (out .. (endsSentence(out) and " " or ". ") .. part) or part
        end
    end
    return out
end
-- Near the root only: a landmark of a screen's layout, visible or not.
function H.hasNamed(root, name)
    local budget = 400
    local function find(object, depth)
        budget = budget - 1
        if budget < 0 then return false end
        if read(object, "Name") == name then return true end
        if depth >= 8 then return false end
        for _, child in ipairs(children(object)) do if find(child, depth + 1) then return true end end
        return false
    end
    return find(root, 0)
end
-- An adapter's claim on a screen root, from its CONTROLLER declaration, or nil. true or a rank
-- number: the x:Name is the controller layout's own (a _c twin, or a controller-only screen such
-- as ActiveSearch). A string: the twin keeps the keyboard's x:Name (ActiveRoll, DialogueHistory,
-- TutorialPopup) and names an element only its controller layout has.
function H.twinClaim(controller, root)
    local claim = controller[tostring(read(root, "Name") or "")]
    if claim == true or type(claim) == "number" then return claim end
    if type(claim) == "string" and H.hasNamed(root, claim) then return claim end
    return nil
end
-- Elements visited by every walk since the last followed scan began, for its slow-scan line.
local walked = 0
local function walk(root, visit, cap, maxDepth)
    local seen, count, path = {}, 0, {}
    local function rec(object, depth, parent)
        if not object or seen[tostring(object)] then return end
        if depth > maxDepth or count >= cap then
            -- Say which limit, where, and the named elements above it: a bare "limit exceeded"
            -- left a silent screen with nothing to tell which walk or which element (2026-12-11).
            local names = {}
            for i = 0, depth - 1 do
                local name = path[i] and read(path[i], "Name")
                if type(name) == "string" and name ~= "" then names[#names + 1] = name end
            end
            error(string.format("Graph UI scan limit exceeded: %s at %s %s, walk from %s %s, path %s",
                depth > maxDepth and ("depth " .. maxDepth) or ("count " .. cap), class(object),
                tostring(read(object, "Name")), class(root), tostring(read(root, "Name")), table.concat(names, "/")))
        end
        seen[tostring(object)] = true
        count = count + 1
        walked = walked + 1
        if not visible(object) then return end
        if visit(object, depth, parent) then return end
        path[depth] = object
        for _, child in ipairs(children(object)) do rec(child, depth + 1, object) end
    end
    rec(root, 0)
    return count
end

local function widgets()
    followCache = setmetatable({}, { __mode = "k" })
    local root = api().GetRoot()
    if not root then return {} end
    local result = {}
    walk(root, function(object)
        if class(object):match("UIWidget$") then
            local name = text(read(object, "ContextName")) or text(read(object, "Name")) or ""
            result[#result + 1] = { object = object, name = name }
            return true
        end
    end, 256, 16)
    return result
end

-- The world object menu (WorldContextMenu.xaml) is always in the tree; its popup is open or not.
-- Every scan runs this, so a tree past the walk's limit counts as no menu instead of raising.
local function worldMenuOpen(widget)
    local opened = false
    pcall(walk, widget.object, function(object)
        local popup = read(object, "ContextMenu")
        if popup and read(popup, "IsOpen") == true then opened = true; return true end
    end, 256, 16)
    return opened
end
local scanned = {}
local function current()
    local all = widgets()
    scanned = all
    local candidate, priority = nil, 0
    local function rank(widget)
        -- An open world menu is in front of everything; the game drives it, the graph follows.
        -- Seen closed, by the game or the layer, it is told to the menu's reader, so the next
        -- opening is a new menu.
        if widget.name == "WorldContextMenu" then
            if worldMenuOpen(widget) then return 11 end
            worldMenuClosed(); return 0
        end
        local declared = followRank(widget)
        if declared then return declared end
        if characterTwin(widget) then return 4 end
        if widget.name == "MessageBox" then return 10 end
        -- A reaction interrupts everything, the combat HUD and a dialogue included.
        if reactionWidget(widget.name) then return reactionPresent(widget) and 9 or 0 end
        if widget.name == "DMSettingsMoreInfo" then return 9 end
        if widget.name == "DMSettings" then return 8 end
        -- The save name popup sits over the save list; both cover the game or main menu.
        if savesWidget(widget.name) then return _G.SaveGraph.POPUP[widget.name] and 9 or 8 end
        if SETTINGS[widget.name] then return 8 end
        if widget.name == "GameMenu" then return 7 end
        if widget.name == "DialogueHistory" or widget.name == "DialogueHistory_c" then return 6 end
        -- A book is read over the inventory or the world it was opened from.
        if widget.name == "Book" or widget.name == "Book_c" then return 6 end
        if widget.name == "ActiveRoll" or widget.name == "ActiveRoll_c" then return 5 end
        if DIALOGUE[widget.name] then return 3 end
        if CHARACTER[widget.name] then return 4 end
        if lootWidget(widget) then return 4 end
        local panel = panelFor(widget.name, widget)
        if panel then return (not panel.present or panel.present(widget)) and (panel.rank or 4) or 0 end
        if journalWidget(widget) then return 4 end
        if inventoryWidget(widget) then return 4 end
        if combatWidget(widget) then return 4 end
        -- A tutorial can stay in the tree with its content collapsed.
        if tutorialWidget(widget.name) then return tutorialPresent(widget) and 6 or 0 end
        if MENUS[widget.name] or SETTINGS[widget.name] then return 1 end
        return 0
    end
    local weights = {}
    for _, widget in ipairs(all) do
        -- These screens own their own native input path, including AnyKey on
        -- the splash. A still-visible menu underneath must not claim it.
        if widget.name == "LoadingScreen" or widget.name == "SplashScreen" then
            return nil, "startup screen: " .. widget.name
        end
        local weight = rank(widget)
        weights[widget] = weight
        if weight > 0 and weight >= priority then candidate, priority = widget, weight end
    end
    if not candidate then return nil, "no supported screen" end
    -- The action radial is modal in the game's own state machine (Controller.xaml): the HUD
    -- around it stays visible and interactive, but none of it takes the pad while it is open.
    if combatWidget(candidate) and followedBy(candidate) == "CombatGraph" then return candidate end
    -- An unrelated interactive widget can be a modal over a still-visible menu.
    -- Yield to its reader instead of activating the menu behind it.
    -- A message box is modal in the game's state machine too (GameOverMessageBox, IsModal): the
    -- HUD it opens over stays visible and full of buttons, and none of it is a modal over the box
    -- (heard 2026-12-03: the party fell on the pad, and the graph stood aside for the HUD).
    local box = candidate.name == "MessageBox" or candidate.name == "ModVerification"
    local overHud = (box or DIALOGUE[candidate.name] or lootWidget(candidate) or tutorialWidget(candidate.name)
        or journalWidget(candidate) or inventoryWidget(candidate) or combatWidget(candidate)
        or reactionWidget(candidate.name) or panelFor(candidate.name)) and _G.Pad and _G.Pad.HUD_WIDGETS
    for _, widget in ipairs(all) do
        -- The controller HUD is listed by x:Name (PartyLine_c); its ContextName is the keyboard's.
        local hud = overHud
            and (overHud[widget.name] or overHud[tostring(read(widget.object, "Name") or "")])
        if widget ~= candidate and weights[widget] == 0 and not PASSIVE[widget.name] and not hud then
            local interactive = false
            walk(widget.object, function(object)
                if interactive then return true end
                local kind = class(object)
                if kind:find("Button", 1, true) or kind:find("TextBox", 1, true)
                    or kind:find("PasswordBox", 1, true) or read(object, "IsKeyboardFocused") == true then
                    interactive = true
                end
            end, 4096, 48)
            if interactive then return nil, "overlay: " .. widget.name end
        end
    end
    return candidate
end

-- A Tag is a caption when the game binds one there (controller prompts, message box buttons);
-- a literal Tag in the XAML is a marker for its own triggers and never text: noEdit,
-- OnlyWithProfile, ExpanderGroup, notEnabled, UI_HUD_..., numbers, True/False. Markers are
-- ASCII words without spaces that start lowercase, run capitalised words together, or carry
-- digits or underscores. (Heard live 2026-12-02: every mod row read "noEdit".)
local MARKER_WORDS = { True = true, False = true, Checked = true }
local function caption(value)
    local s = text(value)
    if not s or s:find("%s") then return s end
    for i = 1, #s do if s:byte(i) > 127 then return s end end -- translated text, never a marker
    if MARKER_WORDS[s] or s:match("^%l") or s:find("%l%u") or s:find("[%d_]") then return nil end
    return s
end
local function label(object)
    local direct = caption(read(object, "Tag")) or text(read(object, "Content")) or renderedText(object)
    if direct then return direct end
    local content = read(object, "Content")
    if content and type(content) ~= "string" and type(content) ~= "number" and type(content) ~= "boolean" then
        direct = text(read(content, "Name"))
        if direct then return direct end
    end
    local words, seen = {}, {}
    walk(object, function(child)
        local word = renderedText(child)
        if word and not seen[word] then seen[word] = true; words[#words + 1] = word end
        if word then return true end -- the complete TextBlock includes its Runs
    end, 160, 20)
    return #words > 0 and table.concat(words, ", ") or nil
end

local newGameAdapter, characterAdapter, dialogueAdapter, lootAdapter, tutorialAdapter, savesAdapter, journalAdapter
local inventoryAdapter, combatAdapter, reactionAdapter
local function reactionAdapterFor()
    if not reactionAdapter then
        reactionAdapter = _G.ReactionGraph.new({ read = read, text = text, walk = walk, class = class,
            renderedText = renderedText, buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
    end
    return reactionAdapter
end
local panelsAdapter
panelFor = function(name, widget)
    if not _G.PanelsGraph then return nil end
    if not panelsAdapter then
        panelsAdapter = _G.PanelsGraph.new({ read = read, text = text, walk = walk, class = class, characterName = characterName,
            renderedText = renderedText, documentLines = documentLines, api = api, label = label,
            buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, twinClaim = H.twinClaim,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
    end
    local panel = panelsAdapter.find(name, widget)
    -- A twin another adapter follows (Trade_c, RewardPanel_c, the camp) shares the keyboard
    -- panel's ContextName and is that adapter's.
    local follower = panel and widget and followedBy(widget)
    if follower and follower ~= "PanelsGraph" then return nil end
    return panel
end
reactionPresent = function(widget) return reactionAdapterFor().present(widget) end
local function combatAdapterFor()
    if not combatAdapter then
        combatAdapter = _G.CombatGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, read = read, text = text, walk = walk,
            time = function() return H.time() end, trace = function(line) H.trace(line) end,
            -- A real click on a game button (its Click triggers run), as the mod manager's rows.
            press = function(control) return api().Activate(control) == true end,
            -- A wheel's pointed item, as the stick sets it (the quick menu's d-pad steps).
            select = function(list, index)
                local ok, done = pcall(api().SetControlValue, list, "SelectedIndex", index)
                return ok and done == true
            end,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end,
            speak = function(line) H.speak(line, true) end })
    end
    return combatAdapter
end
local function inventoryAdapterFor()
    if not inventoryAdapter then
        inventoryAdapter = _G.InventoryGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, read = read, text = text, walk = walk, class = class, label = label,
            renderedText = renderedText, api = api, time = function() return H.time() end,
            recordGap = function(what, example) pcall(H.recordGap, what, example) end,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end,
            log = function(message) H.log(message) end })
    end
    return inventoryAdapter
end
local function journalAdapterFor()
    if not journalAdapter then
        journalAdapter = _G.JournalGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, read = read, text = text, walk = walk, class = class, label = label,
            renderedText = renderedText, api = api,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end,
            log = function(message) H.log(message) end })
    end
    return journalAdapter
end
local function savesAdapterFor()
    if not savesAdapter then
        savesAdapter = _G.SaveGraph.new({ read = read, text = text, walk = walk, class = class, label = label,
            renderedText = renderedText, api = api, buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
    end
    return savesAdapter
end
local function tutorialAdapterFor()
    if not tutorialAdapter then
        tutorialAdapter = _G.TutorialGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, sentences = H.sentences, read = read, walk = walk, class = class, label = label,
            renderedText = renderedText, translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end, twinClaim = H.twinClaim })
    end
    return tutorialAdapter
end
tutorialPresent = function(widget) return tutorialAdapterFor().present(widget) end
-- Mod windows drawn with the extender's IMGUI (Trials of Tav, the Mod Configuration Menu).
local imguiAdapter
local function imguiAdapterFor()
    if not _G.ImguiGraph or not Ext.IMGUI or not (Ext.Types and Ext.Types.GetObjectType) then return nil end
    if not imguiAdapter then
        imguiAdapter = _G.ImguiGraph.new({
            typeOf = function(object) return Ext.Types.GetObjectType(object) end,
            isImgui = function(value)
                if type(value) ~= "userdata" then return false end
                local ok, kind = pcall(Ext.Types.GetValueType, value)
                return ok and kind == "ImguiObject"
            end,
            windows = Ext.IMGUI.GetWindows and function()
                local ok, list = pcall(Ext.IMGUI.GetWindows)
                return ok and list or {}
            end or nil,
            -- Mods is the state's global; this module's own globals reach it through their index.
            mods = function() return Mods end,
            translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end,
            now = function() return H.time() end,
            log = function(message) H.log(message) end })
    end
    return imguiAdapter
end
-- An open mod window takes the keys before the game's screen beneath it, but not before a box
-- the game asks a question in (Trials asks its own questions in one).
local OVER_MOD_WINDOWS = { MessageBox = true }
local function modWindow(widget)
    if widget and OVER_MOD_WINDOWS[widget.name] then return nil end
    local adapter = imguiAdapterFor()
    if not adapter then return nil end
    local ok, window = pcall(adapter.window, H.time())
    return ok and window or nil, adapter
end
worldMenuClosed = function() if inventoryAdapter then inventoryAdapter.worldMenuClosed() end end
local function characterAdapterFor()
    if not characterAdapter then
        if not _G.CharacterGraph then return nil end
        characterAdapter = _G.CharacterGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, read = read, text = text, renderedText = renderedText, walk = walk,
            class = class, children = children, translate = function(key, fallback) return H.translate(key, fallback) end,
            format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
    end
    return characterAdapter
end
-- The BG3Access tab: the mod settings (a11y-world's n.settings, the same model Ctrl+Shift+M opens
-- in the world) as a page of the layer's own after the game's Options tabs, as the character
-- sheet is after Inventory. The game's page stays up under it; its rows and buttons give way to
-- the mod's while the tab is chosen. The tab's top lists the pages (navigation, key bindings,
-- audio glossary); Enter opens one, Escape goes back up and, from the top, is the game's Back.
local modView -- { widget, page } while the tab is chosen
local function modSettings()
    local world = _G.WorldUI and _G.WorldUI.nav
    return world and world.settings or nil
end
-- Leaving the tab (another screen, another Options page) drops a capture still waiting, so the
-- next key is never taken as a binding unasked.
local function leaveMod()
    modView = nil
    local model = modSettings()
    if model and model.listening() then model.cancel() end
end
local MOD_ROLE = { boolean = "TickBox", values = "ComboBox", delta = "Slider" }
local MOD_TAB = "tab/BG3Access"
-- Rewrites an Options snapshot when the mod settings exist: the tab is added after the game's
-- tabs and, while it is chosen, its page replaces the game's. "capture" while a binding waits
-- for its new key: the graph then stands aside, as for the game's own key capture, and the key
-- reaches the world's input (settings.listen).
-- On the pad (pad true) the game drives its Options and the graph follows them; the tab is
-- listed there too, seventh of seven as on the keyboard, and RB on the game's last tab opens
-- it, as RB moves on through the game's tabs (issue #50, 2026-12-15: the pad had no way in). While it is
-- open the layer takes the pad (padOwn): the d-pad, A and B work as the arrows, Enter and Escape
-- do on the keyboard, and LB, or B from the pages, goes back to the game's last tab.
local function modTab(widgetId, snapshot, bindings, pad)
    local model = modSettings()
    if not model then return end
    if modView and modView.widget ~= widgetId then leaveMod() end
    local view = modView
    if view and model.listening() then return "capture" end
    local entries, tabsEnd, chosenTab, lastTab = {}, 0, nil, nil
    for _, entry in ipairs(snapshot.entries) do
        if entry.stop == "tabs" then
            entries[#entries + 1] = entry
            tabsEnd = #entries
            lastTab = entry.key
            if entry.selected == true then chosenTab = entry.key end
            local game = bindings[entry.key]
            if view and game then
                -- Under the mod's page the game's chosen tab (shown disabled) is a way back to it.
                local current = entry.enabled == false or entry.selected == true
                entry.selected, entry.enabled = nil, true
                game.layer = function(action)
                    if action ~= "activate" then return nil end
                    modView = nil
                    if current then return true end
                end
            end
        elseif not view then entries[#entries + 1] = entry end
    end
    table.insert(entries, tabsEnd + 1, { key = MOD_TAB, label = H.translate("ModSettingsTab", "BG3Access"),
        role = "Button", stop = "tabs", selected = view and true or nil, activate = true })
    bindings[MOD_TAB] = { layer = function(action)
        if action == "focus" then return true end
        if action ~= "activate" then return false end
        if not modView then modView = { widget = widgetId } end
        return true
    end }
    snapshot.entries = entries
    if not view then
        if model.listening() then model.cancel() end
        if pad and chosenTab and chosenTab == lastTab then snapshot.padShoulders = { RIGHT = MOD_TAB } end
        return
    end
    if pad then
        -- The game's focus stays on its own page under the mod's; the graph's cursor is the layer's.
        snapshot.padOwn, snapshot.noGameFocus = true, true
        -- RB stays on the tab, the last one: the game's would turn its page over under the mod's.
        snapshot.padShoulders = { LEFT = chosenTab, RIGHT = MOD_TAB }
    end
    local list = view.page and model.rows(view.page) or model.pages()
    snapshot.title = view.page and model.title(view.page) or H.translate("ModSettingsTab", "BG3Access")
    local place = "BG3Access/" .. (view.page or "pages")
    snapshot.key, snapshot.context = snapshot.key .. "/" .. place, snapshot.context .. "/" .. place
    for _, row in ipairs(list) do
        local key = "mod/" .. place .. "/" .. model.id(row)
        local value = model.value(row)
        local role = row.binding and "KeyBinding" or nil
        for field, name in pairs(MOD_ROLE) do if row.key and row[field] ~= nil then role = name end end
        entries[#entries + 1] = { key = key, label = model.label(row), value = value ~= "" and value or nil,
            role = role or (row.padKey and "Text" or nil), stop = "mod",
            activate = (not row.key and not row.padKey) or row.boolean == true, adjust = row.key ~= nil }
        -- A page opens on its first row; the pages, chosen from the tab, stay on the tab. The pad has
        -- no cursor on the tabs (RB opened them), so there the pages open on their first row too.
        if (view.page or pad) and not snapshot.initialKey then snapshot.initialKey = key end
        bindings[key] = { layer = function(action, direction)
            if action == "focus" then return true end
            if action == "adjust" then return model.change(row, direction < 0 and -1 or 1) end
            if action ~= "activate" then return false end
            if row.page then modView.page = model.open(row); return true end
            if row.sample then model.play(row.sample); return true end
            if row.binding then
                H.speak(H.translate("PressTheNewKeyOrChordEscapeCancels", "Press the new key or chord. Escape cancels."), true)
                model.listen(row.binding.id, function(result)
                    if result == "conflict" then
                        H.speak(H.translate("ConflictingOrInvalidKeyBinding", "Conflicting or invalid key binding"), true)
                    end
                end)
                return true
            end
            if row.reset or row.resetKeys then
                model.reset(row)
                H.speak(H.translate("DefaultsRestored", "Defaults restored"), true)
                return true
            end
            if row.boolean then return model.change(row, 1) end
            return false
        end }
    end
    -- Escape: up to the pages, and from them the game's own Back (or its page, without one).
    local back = {}
    for field, value in pairs(snapshot.back and bindings[snapshot.back] or {}) do back[field] = value end
    local hasBack = snapshot.back ~= nil
    back.layer = function(action)
        if action ~= "activate" then return false end
        if modView and modView.page then modView.page = nil; return true end
        modView = nil
        -- On the pad B leaves the tab for the game's last one; a second B is the game's own.
        if pad or not hasBack then return true end
    end
    bindings["mod/back"] = back
    snapshot.back = "mod/back"
end
local function inspectUncached(widget)
    -- A context menu the game opened on a followed screen (the pad's X) is read before the screen.
    if _G.InventoryGraph and followedTwin(widget) then
        local menu, menuBindings = inventoryAdapterFor().followMenu(widget)
        if menu then return menu, menuBindings end
    end
    if reactionWidget(widget.name) then return reactionAdapterFor().inspect(widget) end
    if characterTwin(widget) then return characterAdapterFor().inspect(widget) end
    local panel = panelFor(widget.name, widget)
    if panel then return panel.inspect(widget) end
    if combatWidget(widget) then return combatAdapterFor().inspect(widget) end
    if tutorialWidget(widget.name) then return tutorialAdapterFor().inspect(widget) end
    if savesWidget(widget.name) then return savesAdapterFor().inspect(widget) end
    if journalWidget(widget) then return journalAdapterFor().inspect(widget) end
    if inventoryWidget(widget) then return inventoryAdapterFor().inspect(widget) end
    if lootWidget(widget) then
        if not lootAdapter then
            lootAdapter = _G.LootGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, sentences = H.sentences, read = read, text = text, walk = walk, class = class,
                label = label, renderedText = renderedText,
                translate = function(key, fallback) return H.translate(key, fallback) end,
                format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
        end
        return lootAdapter.inspect(widget)
    end
    if DIALOGUE[widget.name] then
        if not dialogueAdapter then
            if not _G.DialogueGraph then return nil, "dialogue adapter unavailable" end
            dialogueAdapter = _G.DialogueGraph.new({ buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, sentences = H.sentences, read = read, text = text, renderedText = renderedText,
                walk = walk, class = class, children = children, label = label,
                paragraphs = function(value) return _G.A11y and _G.A11y.paragraphs and _G.A11y.paragraphs(value) end,
                translate = function(key, fallback) return H.translate(key, fallback) end,
                format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
        end
        return dialogueAdapter.inspect(widget)
    end
    if CHARACTER[widget.name] then
        if not characterAdapterFor() then return nil, "character creation adapter unavailable" end
        return characterAdapter.inspect(widget)
    end
    -- The mod check's pad twin (ModVerification_c) is followed there as a controller dialog.
    if NEW_GAME[widget.name] or widget.name == "MessageBox" or followedBy(widget) == "NewGameGraph" then
        if not newGameAdapter then
            if not _G.NewGameGraph then return nil, "new game adapter unavailable" end
            newGameAdapter = _G.NewGameGraph.new({ read = read, text = text, renderedText = renderedText, walk = walk,
                class = class, label = label, buttonName = padButton, promptValue = H.promptValue, promptLine = H.promptLine, twinClaim = H.twinClaim,
                translate = function(key, fallback) return H.translate(key, fallback) end,
                format = function(key, fallback, ...) return H.format(key, fallback, ...) end })
        end
        return newGameAdapter.inspect(widget)
    end
    local root, name = widget.object, widget.name
    local gameMenu = name == "GameMenu"
    local settings = SETTINGS[name] == true
    local model = read(root, "DataContext")
    local tab = model and tostring(read(model, "ActiveOptionsID") or name) or name
    -- This overlay captures arbitrary keys, including our navigation keys. The
    -- rest of the keybindings page remains a normal graph screen.
    if model and read(model, "InputBindingVisible") == true then return nil, "keybinding capture" end
    local scope = name .. ":" .. tostring(root) .. ":" .. tab
    local snapshot = { key = name .. "/" .. tab, context = scope, settings = settings,
        entries = {}, title = nil, back = nil }
    local bindings, rows, order, buttons, editing = {}, {}, {}, {}, false
    local menuText, menuWarnings, hasPrimary = {}, {}, false
    local inviteCount, playerCount = 0, 0
    local byModel, optionsList, realized = {}, nil, 0
    local options = settings and read(model, "Options") or nil
    local controllerTemplate = tostring(read(root, "Name") or ""):match("_c$") ~= nil
    -- A controller twin the game drives: read where things are, press nothing.
    local follow = H.twinClaim(HOST_CONTROLLER, root) ~= nil
    local twinNames = follow and TWIN_NAMES[name] or {}
    local inOptions, saveErrors, padBindings = {}, {}, {}
    local page = SETTINGS_PAGES[name]
    local pageText = {}
    if page then snapshot.title = H.translate(page.title, page.fallback) end
    local function addModel(dc, index)
        local itemType = read(dc, "ListItemType")
        if not itemType then return end
        itemType = tostring(itemType)
        local rowText = read(dc, "Text")
        local rowLabel = text(rowText)
        if not rowLabel or itemType == "None" then return end
        local optionId = tostring(read(dc, "OptionType") or "")
        -- Match the option styles' authored visibility rules even when a row
        -- has no container yet. Disabled but visible settings remain readable.
        local optionName = optionId:gsub("_", ""):lower()
        if optionName == "uiscaling"
            or (not controllerTemplate and optionId == "HOLD_TO_END_TURN")
            or (controllerTemplate and optionId == "EXTRA_TOOLTIP_DESCRIPTIONS")
            or (controllerTemplate and optionName == "inputmode" and read(model, "IsConsolePlatform") == true) then return end
        -- Rows without OptionType expose an authored Text handle. Distinct
        -- keyboard commands can translate to the same caption (normal camera
        -- and photo mode), so keep the handle as identity and translate only
        -- for speech. It survives virtualization, model rebuilds, and language
        -- changes without depending on the realized row or an object address.
        if itemType == "String" or itemType == "KeyBinding" or optionId == "" or optionId == "None"
            or optionId == "Invalid" or optionId == "0" then optionId = itemType .. "/" .. rowText end
        local key = "option/" .. optionId
        if rows[key] then
            if tostring(bindings[key].model) ~= tostring(dc) then error("Duplicate setting identity: " .. key) end
            return key
        end
        byModel[tostring(dc)] = key
        rows[key] = { key = key, label = rowLabel, role = itemType, stop = "options",
            enabled = read(dc, "Enabled") ~= false }
        bindings[key] = { model = dc, owner = model, index = index }
        order[#order + 1] = key
        if itemType == "KeyBinding" then
            local slots = read(dc, "Bindings")
            if slots and #slots > 0 then
                rows[key].omit = true
                bindings[key].slots = {}
                for i = 1, #slots do
                    local slotKey = key .. "/binding/" .. i
                    bindings[key].slots[tostring(slots[i])] = slotKey
                    rows[slotKey] = { key = slotKey, label = rowLabel, role = "KeyBinding",
                        stop = "options", enabled = rows[key].enabled }
                    bindings[slotKey] = { model = dc, owner = model, index = index, keybinding = true }
                    order[#order + 1] = slotKey
                end
            end
        end
        return key
    end
    if options then
        if #options > 2048 then error("Graph options collection limit exceeded") end
        for i = 1, #options do addModel(options[i], i) end
        snapshot.optionCount = #options
    end
    local function scanRow(object, key)
        local row, binding = rows[key], bindings[key]
        binding.container = object
        realized = realized + 1
        walk(object, function(child, _, parent)
            local kind, id = class(child), read(child, "Name")
            if id == "PART_ValueLabel" then
                row.displayValue = text(read(child, "Text"))
            end
            -- OptionTemplates_c hides PART_ValueLabel on ordinary sliders and shows the value
            -- inside the slider instead.
            if follow and id == "SelectedOptionText" then row.shownValue = text(read(child, "Text")) end
            if (kind:find("TextBox", 1, true) or kind:find("PasswordBox", 1, true))
                and (read(child, "IsKeyboardFocused") == true or read(child, "IsFocused") == true) then editing = true end
            if id == "Container" then binding.hover = child end
            if row.role == "KeyBinding" and id == "highlight" then binding.hover = parent end
            if row.role == "KeyBinding" then
                if not kind:find("Button", 1, true) then return end
                local argument = read(child, "CommandParameter")
                local slotKey = binding.slots and binding.slots[tostring(argument)]
                if not slotKey then return end
                local slot = bindings[slotKey]
                slot.control, slot.container, slot.hover = child, object, binding.hover
                rows[slotKey].enabled = row.enabled and read(child, "IsEnabled") ~= false
                -- BindingString is a LocaString with a shared ResStr handle and
                -- per-binding arguments. Read the rendered text, including blank,
                -- rather than speaking that handle or translating it without args.
                local rendered
                walk(child, function(part)
                    if class(part) == "TextBlock" then
                        local s = read(part, "Text")
                        if type(s) == "string" then rendered = s; return true end
                    end
                end, 160, 20)
                if rendered ~= nil then rows[slotKey].value = rendered ~= "" and rendered or H.translate("Unbound", "unbound") end
                return true
            end
            if id == "TickBoxButton" or kind:find("TickBox", 1, true) then
                binding.control = child; row.role = "TickBox"
            elseif kind:find("ComboBox", 1, true) then binding.control = child; row.role = "ComboBox"
            elseif kind:match("Slider$") then binding.control = child; row.role = "Slider"
            elseif kind:find("Button", 1, true) and row.role == "Button" then binding.control = child end
        end, 512, 24)
    end
    walk(root, function(object, _, parent)
        local kind = class(object)
        if (kind:find("TextBox", 1, true) or kind:find("PasswordBox", 1, true))
            and (read(object, "IsKeyboardFocused") == true or read(object, "IsFocused") == true) then
            editing = true
        end
        local id = read(object, "Name")
        if follow then
            -- OptionTemplates_c's rows are ContentPresenters inside the ItemsControl Options.
            if (parent and inOptions[tostring(parent)]) or (settings and id == "Options") then
                inOptions[tostring(object)] = true
            end
            -- GameMenu_c says why Save or Load is unavailable as visible text, not a tooltip.
            if gameMenu and (id == "SaveError" or id == "LoadError") then
                saveErrors[id] = renderedText(object)
                return true
            end
            if settings and PAD_BINDING_LISTS[id] then
                walk(object, function(item)
                    if class(item):find("ListBoxItem", 1, true) then
                        local dc = read(item, "DataContext")
                        local line = dc and (label(item) or text(read(dc, "Functionality")))
                        if line then padBindings[#padBindings + 1] = { model = dc, label = line, control = item } end
                        return true
                    end
                end, 512, 24)
                return true
            end
        end
        if gameMenu and id == "PlayerSlot" then
            local tip = read(object, "ToolTip")
            local title = tip and text(read(tip, "Content"))
            if title then
                playerCount = playerCount + 1
                local key = "player/" .. playerCount
                menuText[#menuText + 1] = { key = key, label = title, stop = "multiplayer", speechPosition = false }
                bindings[key] = { passive = true, control = object, tooltipControl = object }
            end
            return true
        end
        if not settings then
            -- Explicit MainMenu.xaml surfaces; decorative art and hidden
            -- panels never become a generic text-reader fallback.
            if MENU_WARNINGS[id] then menuWarnings[MENU_WARNINGS[id]] = true end
            if id == "CurrentGameInfo" then return true end -- Continue's hover preview
            if MENU_TEXT[id] then
                local value = text(read(object, "Text"))
                if value then
                    local key = "text/" .. id
                    menuText[#menuText + 1] = { key = key, label = value, stop = MENU_TEXT[id] }
                    bindings[key] = { passive = true, control = object }
                end
                return true
            end
        end
        if page and kind == "TextBlock" then
            local line = renderedText(object)
            if line and line ~= "" and line ~= snapshot.title and not line:match("^[%s%p]+$") then
                local key = "text/" .. (#pageText + 1)
                pageText[#pageText + 1] = { key = key, label = line, role = "Text", stop = "options" }
                bindings[key] = { passive = true, control = object }
            end
            return true
        end
        local isRow = settings and (kind:find("ListBoxItem", 1, true) or (follow and parent and inOptions[tostring(parent)]))
        local dc = isRow and read(object, "DataContext") or nil
        local itemType = dc and read(dc, "ListItemType") or nil
        local event = dc and read(dc, "EventString") or nil
        if settings and id == "Options" and kind:match("ListBox$") then optionsList = object end
        if settings and kind:find("ListBoxItem", 1, true) and type(event) == "string" then
            local title = label(object) or text(read(dc, "Name"))
            if title then
                local key = "tab/" .. event
                local selected = read(object, "IsSelected") == true
                buttons[#buttons + 1] = { key = key, label = title, role = "Button", stop = "tabs",
                    enabled = read(object, "IsEnabled") ~= false, selected = selected }
                bindings[key] = { control = object, tab = event, owner = model }
                if selected then snapshot.title = title end
                return true
            end
        end
        if itemType then
            local key = byModel[tostring(dc)] or (not options and addModel(dc))
            if key then scanRow(object, key) end
            return true
        end
        local parameter = read(object, "CommandParameter")
        if (id == nil or id == "") and type(parameter) == "string" then id = "command/" .. parameter end
        if follow and kind:find("Button", 1, true) and type(id) == "string" and (PROMPTS[id] or id:match("^command/")) then
            local title = label(object)
            local key = "button/" .. id
            if title and title:match("%S") and not bindings[key] then
                local pad = padButton(PROMPT_EVENT[id] or read(object, "BoundEvent"))
                if pad and PROMPT_HOLD[id] then pad = H.format("PadHold", "hold %s", pad) end
                -- The account prompts are authored disabled and unfocusable, and still answer their button.
                buttons[#buttons + 1] = { key = key, label = title, value = pad, stop = PROMPTS[id] or "actions",
                    enabled = PROMPTS[id] == "account" or read(object, "IsEnabled") ~= false, role = "Button" }
                bindings[key] = { passive = true, control = object }
                if parameter == "CloseWidget" then snapshot.back = key end
            end
            return true
        end
        if kind:find("Button", 1, true) and type(id) == "string" and id ~= "" then
            id = twinNames[id] or id
            local title = label(object)
            if gameMenu and id == "inviteButton" then
                title = text("h5bacb1e0geecag4473g9aa1g3f3ed207377e")
                inviteCount = inviteCount + 1
                id = id .. "/" .. inviteCount
            end
            if title then
                local key = "button/" .. id
                if not bindings[key] then
                    local stop = settings and (TABS[id] and "tabs" or "actions")
                        or (ACCOUNT_BUTTONS[id] and "account" or "menu")
                    if gameMenu and (id:match("^inviteButton/") or id == "CrossplayManagementBtn") then stop = "multiplayer" end
                    local enabled = read(object, "IsEnabled") ~= false
                    buttons[#buttons + 1] = { key = key, label = title, stop = stop,
                        enabled = enabled, selected = TABS[id] and not enabled or nil, role = "Button" }
                    bindings[key] = { control = object, noTooltip = gameMenu and enabled
                        and (id == "SaveGameButton" or id == "LoadGameButton") }
                    if gameMenu and id == "ResumeButton" then hasPrimary = true; snapshot.initialKey = key end
                    if not settings and MENU_PRIMARY[id] then hasPrimary = true end
                    if parameter == "CloseWidget" then snapshot.back = key end
                    if gameMenu and parameter == "CloseGameMenu" then snapshot.back = key end
                    if TABS[id] and not enabled then snapshot.title = title end
                end
                return true
            end
        end
    end, 6000, 64)
    if editing then return nil, "text editing" end
    snapshot.realizedCount = realized
    local function add(entry) snapshot.entries[#snapshot.entries + 1] = entry end
    for _, button in ipairs(buttons) do if button.stop == "tabs" then add(button) end end
    if follow then
        -- The game's cursor never lands on a line of text: on the pad the page's lines join its
        -- title (SensitiveSettings_c: the explanation over the switch).
        -- The title's own full stop goes: the title is said with one after it.
        local lines = { snapshot.title }
        for _, entry in ipairs(pageText) do lines[#lines + 1] = entry.label; bindings[entry.key] = nil end
        if #pageText > 0 then snapshot.title = (H.sentences(lines):gsub("%.$", "")) end
    else
        for _, entry in ipairs(pageText) do add(entry) end
    end
    local region
    for _, key in ipairs(order) do
        local row, binding = rows[key], bindings[key]
        local control = binding.control
        if follow and row.role == "String" then
            -- A heading is never focused on the pad: it titles the rows below it, said once
            -- when the game's cursor crosses into them.
            row.omit, region = true, key
            snapshot.regionTitles = snapshot.regionTitles or {}
            snapshot.regionTitles[key] = row.label
        elseif follow then row.region = region end
        if row.role == "TickBox" then row.value = read(binding.model, "Value")
        elseif row.role == "Slider" then
            row.value = row.displayValue or row.shownValue or read(binding.model, "Value")
            row.valueSource = row.displayValue and "PART_ValueLabel.Text"
                or row.shownValue and "SelectedOptionText.Text" or "model.Value"
        elseif row.role == "ComboBox" then
            local selected = read(binding.model, "SelectedItem")
            local displayed = control and text(read(control, "Text")) or nil
            row.value = displayed or (selected and text(read(selected, "Name")) or nil)
            row.valueSource = displayed and "control.Text" or "model.SelectedItem.Name"
        end
        binding.list = optionsList
        row.ready = binding.container ~= nil and (not binding.keybinding or row.value ~= nil)
        row.activate = not follow and (row.role == "Button" or row.role == "TickBox" or binding.keybinding)
        row.adjust = not follow and (row.role == "Slider" or row.role == "ComboBox")
        if not row.omit then add(row) end
    end
    if follow and #padBindings > 0 then
        -- Nothing on this page takes the pad's focus: the list is said whole when it opens.
        local names, whole = {}, {}
        for property, spec in pairs(PAD_BINDINGS) do
            local vm = read(model, property)
            if vm then names[tostring(vm)] = spec end
        end
        for i, item in ipairs(padBindings) do
            local spec = names[tostring(item.model)]
            local button = spec and (spec.event and padButton(spec.event) or (spec.key and H.translate(spec.key, spec.fallback)))
            local key = "binding/" .. i
            add({ key = key, label = item.label, value = button, stop = "bindings", role = "Text" })
            bindings[key] = { passive = true, control = item.control }
            whole[#whole + 1] = H.promptLine(item.label, button)
        end
        snapshot.title = (snapshot.title or H.translate("h19d0ff4bgd4d3g4d93gbcdaga7e6a1b1f125", "Options"))
            .. ". " .. table.concat(whole, ". ")
        snapshot.noGameFocus = true
    end
    if follow and gameMenu then
        local disabled = {}
        for _, button in ipairs(buttons) do if button.enabled == false then disabled[button.key] = button end end
        local save, load = disabled["button/SaveGameButton"], disabled["button/LoadGameButton"]
        -- When both are blocked for one reason the game shows one line, in LoadError.
        if save then save.reason = saveErrors.SaveError or (load and saveErrors.LoadError) or nil end
        if load then load.reason = saveErrors.LoadError end
    end
    if follow and not settings then
        -- The twins' footer TextBlocks have no x:Name; they bind these model fields.
        local footer = { LegalLine = read(model, "LegalLine"), VersionString = read(read(model, "Data"), "VersionString") }
        for _, id in ipairs({ "LegalLine", "VersionString" }) do
            local value = text(footer[id])
            if value then
                local key = "text/" .. id
                menuText[#menuText + 1] = { key = key, label = value, stop = "information" }
                bindings[key] = { passive = true, control = root }
            end
        end
    end
    for _, button in ipairs(buttons) do
        -- RestoreToDefaultButton is a controller hold action, not a tap; on a followed twin the game presses everything.
        button.activate = not follow and button.key ~= "button/RestoreToDefaultButton"
        if menuWarnings[button.key] then
            -- This is the authored tooltip of the visible warning icon.
            button.value = text("h61df9aeag7c90g43cbgaac8g1c3d458ebcee")
        end
        if button.stop ~= "tabs" and button.stop ~= "account" and button.stop ~= "multiplayer" then
            add(button)
            if not settings and not snapshot.initialKey and button.enabled then snapshot.initialKey = button.key end
        end
    end
    for _, button in ipairs(buttons) do if button.stop == "account" then add(button) end end
    for _, entry in ipairs(menuText) do if entry.stop == "account" then add(entry) end end
    for _, entry in ipairs(menuText) do if entry.stop == "multiplayer" then add(entry) end end
    for _, button in ipairs(buttons) do if button.stop == "multiplayer" then add(button) end end
    for _, entry in ipairs(menuText) do if entry.stop == "information" then add(entry) end end
    if not settings then
        if not hasPrimary then return nil, gameMenu and "game menu opening" or "main menu opening" end
        -- The game's main buttons appear 100 ms apart. Wait for their entry
        -- set to settle before taking input or choosing initial focus.
        snapshot.attachDelay = 250
        snapshot.stopTitles = { account = text("hc019bff0g8d60g4131gb9dag0c716bfaf7f6") or H.translate("hc019bff0g8d60g4131gb9dag0c716bfaf7f6", "Larian account"),
            information = H.translate("Information", "Information"), menu = (gameMenu and H.translate("GameMenu", "Game menu") or H.translate("h7c03e707g0f8cg4bf2g8772g315774fc4fa4", "Main menu")),
            multiplayer = H.translate("h908649e6gdfe9g4a44g8bf3ga66cc295f28e", "Multiplayer") }
        if gameMenu then snapshot.title = H.translate("GameMenu", "Game menu") end
    end
    if not settings then leaveMod()
    elseif (follow or not controllerTemplate) and not page and modTab(tostring(root), snapshot, bindings, follow) == "capture" then
        return nil, "keybinding capture"
    end
    if #snapshot.entries == 0 then return nil, "empty screen: " .. name end
    return snapshot, bindings
end

-- Whether the extender gave up on the interface in this update. Past its wait (a mod's UI
-- handler can hold the interface, bg3se 258caf7) every later read raises until the update ends,
-- and reads that put up with a failure (children, walk) hand back a screen with parts missing:
-- the pad's Options pages were attached with no settings and the controller page with no
-- buttons, and that is what was said (issue #50, 2026-12-15). One read at the end of a scan
-- tells: it raises if any read in the update was refused.
local function interfaceBusy(widget)
    local ok, err = pcall(api().Read, widget.object, "Name")
    return not ok and tostring(err):find("interface is busy", 1, true) ~= nil, err
end
-- finish(snapshot, bindings), when given, runs on a found screen with the same read cache.
-- A scan the interface was busy for is no reading of the screen: it raises, so the update skips
-- it (a11y-graph-nav) and nothing of it is said or kept.
local function inspect(widget, finish)
    inspectionCache = { properties = {}, children = {} }
    local ok, snapshot, bindings = pcall(function()
        local found, details = inspectUncached(widget)
        if found and finish then finish(found, details) end
        return found, details
    end)
    inspectionCache = nil
    if not ok then error(snapshot) end
    local busy, err = interfaceBusy(widget)
    if busy then error(err) end
    return snapshot, bindings
end

-- The game's own focus on a controller screen. FocusedElement on the widget root names it on
-- every _c screen visited live (2026-12-02: main menu, load, mod check); the legacy reader's
-- chain through IsKeyboardFocusWithin to IsFocused is the fallback (a11y-pad.lua widgetFocus).
local function gameFocus(root)
    local element = read(root, "FocusedElement")
    if element then return element, "FocusedElement" end
    local object = root
    for _ = 1, 64 do
        local nextObject
        for _, child in ipairs(children(object)) do
            if read(child, "IsKeyboardFocusWithin") == true or read(child, "IsFocused") == true then
                nextObject = child; break
            end
        end
        if not nextObject then return nil end
        object = nextObject
        if read(object, "IsFocused") == true then return object, "chain" end
    end
end
-- The entry that stands for the game's focused element: one whose control, container or hover
-- it is, else one bound to the same view-model, else one whose container holds it. Entries are
-- tried in screen order, so a shared model resolves to its first row.
local function focusKeyFor(root, snapshot, bindings)
    local element, source = gameFocus(root)
    if not element then return nil end
    local id, model = tostring(element), read(element, "DataContext")
    for _, entry in ipairs(snapshot.entries) do
        local b = bindings[entry.key]
        if b and ((b.control and tostring(b.control) == id) or (b.container and tostring(b.container) == id)
            or (b.hover and tostring(b.hover) == id)) then return entry.key, source end
    end
    if model then
        for _, entry in ipairs(snapshot.entries) do
            local b = bindings[entry.key]
            if b and b.model and tostring(b.model) == tostring(model) then return entry.key, source end
        end
    end
    -- The holder is found by climbing from the focused element (Graph.Parent): a few steps, where
    -- searching every holder's subtree walked 3400 elements, 20 ms a scan, whenever the focus sat
    -- on something unlisted (2026-12-07: the sheet's stats, the game's empty anchors).
    if api().Parent then
        local holders = {}
        for _, entry in ipairs(snapshot.entries) do
            local b = bindings[entry.key]
            local holder = b and (b.container or b.control)
            if holder and not holders[tostring(holder)] then holders[tostring(holder)] = entry.key end
        end
        local stop, current = tostring(root), element
        for _ = 1, 64 do
            local ok, up = pcall(api().Parent, current)
            if not ok or not up or tostring(up) == stop then break end
            if holders[tostring(up)] then return holders[tostring(up)], source end
            current = up
        end
        return nil, source
    end
    for _, entry in ipairs(snapshot.entries) do
        local b = bindings[entry.key]
        local holder = b and (b.container or b.control)
        if holder then
            local inside = false
            -- A container too large to search is simply not the one (the walk raises at its cap).
            pcall(walk, holder, function(object)
                if tostring(object) == id then inside = true; return true end
                return inside
            end, 400, 32)
            if inside then return entry.key, source end
        end
    end
    return nil, source
end
H.gameFocus = gameFocus
-- Where the game's focus sits in a grid the pad walks (trade, loot, the bags, the camp's
-- supplies, mods): the cell that is a child of an ls:LSGrid. The grid stamps each cell with its
-- place, the attached LSGrid.Row and LSGrid.Column, read through the grid (Ext.Graph.ReadAttached;
-- Read looks a name up on the element's own class only). The order of the grid's children is no
-- guide: the focused cell is drawn on top and so listed last (2026-12-07: every cell of a bag said
-- "38 of 38", and the same cell "28 of 38" once the focus had left the grid). The place is one
-- answer, said in one part (entry.position): the cell's number in reading order and the number of
-- cells, with its row and column where the grid has two rows and two columns or more.
local gridGapNoted
local function gridPlace(root, element)
    local attached = api().ReadAttached
    if not element or not attached then return nil end
    local cell, grid = element, nil
    for _ = 1, 8 do
        local parent = above(cell, root, function() return true end)
        if not parent then return nil end
        if class(parent):match("LSGrid$") then grid = parent break end
        cell = parent
    end
    local columns = grid and tonumber(read(grid, "Columns"))
    if not columns or columns < 1 then return nil end
    columns = math.floor(columns)
    local function stamp(child)
        local okRow, foundRow, row = pcall(attached, child, grid, "Row")
        local okColumn, foundColumn, column = pcall(attached, child, grid, "Column")
        if okRow and okColumn and foundRow and foundColumn then return tonumber(row), tonumber(column) end
    end
    local row, column = stamp(cell)
    if not row or not column then
        if not gridGapNoted and H.recordGap then
            gridGapNoted = true
            H.recordGap("grid place unread: " .. class(cell) .. " in " .. class(grid), tostring(row) .. "," .. tostring(column))
        end
        return nil
    end
    -- Rows and columns are counted from the grid's first cell, whatever number the game starts at.
    local count, firstRow, firstColumn, lastRow = 0, row, column, row
    for _, child in ipairs(children(grid)) do
        if visible(child) then
            local r, c = stamp(child)
            if r and c then
                count = count + 1
                firstRow, firstColumn, lastRow = math.min(firstRow, r), math.min(firstColumn, c), math.max(lastRow, r)
            end
        end
    end
    row, column = row - firstRow + 1, column - firstColumn + 1
    local place = { index = (row - 1) * columns + column, count = count }
    if columns >= 2 and lastRow > firstRow then place.row, place.column = row, column end
    return place
end
-- The game's focus on something no adapter lists (heard 2026-12-03: the character sheet's tabs
-- after a bumper, a feature group's header) is said by its own text, under a stop of its own so
-- that it never splits another stop, and recorded as a gap. The game's empty navigation anchors
-- (WidgetNavigationPrimaryFakeElement and its twin) have no text and stay unsaid.
-- Its text is captured once per element until the focus is back on a listed entry, so the game
-- stepping between its two anchors records each once, not on every press (24 lines, 2026-12-07);
-- a capture that fails (an element past the tooltip scan limit, such as a whole panel) leaves it
-- unsaid rather than silencing the screen.
local unlistedSeen = {}
local function unlistedFocus(widget, snapshot, bindings, source)
    local element = gameFocus(widget.object)
    if not element then return nil end
    local name, tag = read(element, "Name"), read(element, "Tag")
    local lines = unlistedSeen[tostring(element)]
    if not lines then
        local ok, captured = pcall(documentLines, element)
        lines = ok and captured or {}
        unlistedSeen[tostring(element)] = lines
        pcall(H.recordGap, table.concat({ "unlisted focus:", tostring(read(widget.object, "Name") or widget.name),
            class(element), tostring(name or "-"), type(tag) == "string" and tag ~= "" and tag or "-" }, " "),
            ok and (lines[1] or "no text") or "capture failed: " .. tostring(captured))
    end
    if #lines == 0 then return nil end
    -- Keyed by its text too: the sheet's unnamed stats are all ContentControls, and one key for
    -- all of them made a step from one to the next a press that "left the focus", said twice.
    local key = "unlisted/" .. tostring(name or class(element)) .. "/" .. tostring(lines[1])
    snapshot.entries[#snapshot.entries + 1] = { key = key, label = table.concat(lines, ", "), stop = "unlisted",
        role = "Text", speechRole = false, enabled = true, speechPosition = false }
    bindings[key] = { passive = true, control = element }
    return key, source
end
-- The game builds a keyboard screen only once it has left the pad (any key, the mouse), and then
-- no controller twin is left in the tree; the extender's flag turns only on a navigation key.
-- padInterfaceSeen: the game has shown its controller interface since the flag last said keyboard.
local padInterfaceSeen = false
-- Asked of the scan current() just made.
local function keyboardInterface()
    for _, widget in ipairs(scanned) do
        local name = read(widget.object, "Name")
        if type(name) == "string" and name:sub(-2) == "_c" then return false end
    end
    return true
end

-- A scan slower than this is logged by its parts (2026-12-07: the bags and the character sheet
-- took 16 ms on average, every 100 ms, against 3 to 9 elsewhere), as the world logs its own.
-- Keyboard screens are logged too since 2026-12-09, when the action bar took 17 ms a scan.
local SCAN_SLOW_MS = 10
local function clock() local micro = Ext.Utils and Ext.Utils.MicrosecTime; return micro and micro() / 1000 or H.time() end
-- When a screen is read whole: one rule for the keyboard and the pad. The graph scans ten times
-- a second and on every press, and a whole read of the action bar, the journal or the bags took
-- 7 to 17 ms (2026-12-08), most of it reading again what had not changed. A screen that says
-- how it changes (its adapter's SETTLED twins, or a read that carries `settled` or a `mark`) is
-- read whole only when
--   (a) the player pressed something: a key or pad chord reached the graph, or the pad moved at
--       all, within INPUT_SETTLE_MS. The game answers a press over a few frames, so every scan
--       in that time reads the screen whole;
--   (b) its mark changed: the widget, the game's focused element and that element's view model,
--       and whatever the adapter's own `mark` adds (the action bar: its character, resources and
--       turn). A change the mark catches is heard at the next scan;
--   (c) another screen came up, or this one is younger than ARRIVAL_MS: a screen fills in after
--       it opens (the save list loads, the main menu shows its buttons 100 ms apart);
--   (d) REREAD_MS passed since the last whole read: the safety net for what no mark covers (an
--       item the game moves by itself, a label it rewrites), which is heard within that time.
-- In between, a scan reads the widget list and the mark, and the last read stands. A screen
-- that says nothing is read whole on every scan, as before. No action uses a kept read:
-- H.perform, H.tooltip and the rest inspect the live screen themselves.
-- REREAD_MS is a second: the bound the pad's settled screens have been heard with since
-- 2026-12-07, short enough that a change nobody pressed for is not missed by a player waiting
-- on it, and a tenth of the scans. INPUT_SETTLE_MS is the pad's old PAD_SETTLE_MS.
local INPUT_SETTLE_MS, REREAD_MS, ARRIVAL_MS = 400, 1000, 1000
local lastRead -- { widget, mark, at, snapshot }: the last whole read of a screen with a mark
local inputAt, padSeen, padAt, shownWidget, shownAt
-- A key or pad chord reached the graph (a11y-graph-nav, before it scans).
function H.inputSeen(at) inputAt = at end
-- Whether the player is pressing: a key the graph took, or anything on the pad (any button or
-- stick, either way), within INPUT_SETTLE_MS. Called on every scan, to see the pad change.
local function settling(now)
    local pad = _G.Pad and _G.Pad.lastPad
    if pad ~= padSeen then padSeen, padAt = pad, now end
    return (inputAt ~= nil and now - inputAt < INPUT_SETTLE_MS) or (padAt ~= nil and now - padAt < INPUT_SETTLE_MS)
end
local function settledScreen(widget)
    local adapter = _G[followedBy(widget) or ""]
    local claim = adapter and adapter.SETTLED
    return claim ~= nil and claim[tostring(read(widget.object, "Name") or "")] == true
end
local function marked(widget, snapshot)
    return snapshot.mark ~= nil or snapshot.settled == true or settledScreen(widget)
end
-- The screen's mark, read live; nil when the adapter cannot tell, and the screen is read whole.
-- The adapter's own mark is handed the live widget: the snapshot it was made with may be a tick
-- old, and every game object in it is dead by then (the extender ends their lifetime with the
-- tick). A mark that fails is logged, once per error, since the screen then never keeps a read.
local markError
local function screenMark(widget, snapshot)
    local element = gameFocus(widget.object)
    local parts = { tostring(widget.object), tostring(element), tostring(element and read(element, "DataContext")) }
    if snapshot.mark then
        local ok, own = pcall(snapshot.mark, widget)
        if not ok and markError ~= tostring(own) then
            markError = tostring(own)
            H.trace("mark failed " .. tostring(widget.name) .. ": " .. markError)
        end
        if not ok or own == nil then return nil end
        parts[#parts + 1] = tostring(own)
    end
    return table.concat(parts, "|")
end
-- The last whole read while it still stands for the screen on display, or nil and why not:
-- first (no read kept), arrival, input, interval or mark, as the refresh line counts them.
local function kept(widget, now, pressed)
    local last = lastRead
    if not last or last.widget ~= tostring(widget.object) then return nil, "first" end
    if now - shownAt < ARRIVAL_MS then return nil, "arrival" end
    if pressed or last.pressed then return nil, "input" end
    if now - last.at >= REREAD_MS then return nil, "interval" end
    local mark = screenMark(widget, last.snapshot)
    if not mark or mark ~= last.mark then return nil, "mark" end
    return last.snapshot
end
-- A read made while the player presses is not kept: the next scan after the press settles
-- reads whole again, and that read is kept.
local function remember(widget, snapshot, now, pressed)
    lastRead = nil
    if not marked(widget, snapshot) then return end
    if pressed then lastRead = { widget = tostring(widget.object), pressed = true }; return end
    local mark = screenMark(widget, snapshot)
    if mark then lastRead = { widget = tostring(widget.object), mark = mark, at = now, snapshot = snapshot } end
end
-- How a marked screen was read, one line per screen and at most every REFRESH_LINE_MS:
-- "refresh HotBar: whole 25 (input 10, mark 6, interval 9) 14.2 ms avg, kept 270 0.4 ms avg".
-- The next session's answer to what the rule saves, and which reason still reads most.
local REFRESH_LINE_MS = 30000
local REASONS = { "input", "mark", "interval", "arrival", "first" }
local tally
local function flushTally()
    if tally and tally.whole + tally.kept > 0 then
        local reasons = {}
        for _, why in ipairs(REASONS) do
            if tally.reasons[why] then reasons[#reasons + 1] = why .. " " .. tally.reasons[why] end
        end
        H.trace(string.format("refresh %s: whole %d (%s) %.1f ms avg, kept %d %.1f ms avg", tally.name, tally.whole,
            table.concat(reasons, ", "), tally.wholeMs / math.max(tally.whole, 1), tally.kept, tally.keptMs / math.max(tally.kept, 1)))
    end
    tally = nil
end
local function tallied(widget, why, cost, now)
    local id = tostring(widget.object)
    if tally and (tally.widget ~= id or now - tally.since >= REFRESH_LINE_MS) then flushTally() end
    tally = tally or { widget = id, name = tostring(widget.name), since = now, whole = 0, kept = 0, wholeMs = 0, keptMs = 0, reasons = {} }
    if why == "kept" then tally.kept, tally.keptMs = tally.kept + 1, tally.keptMs + cost
    else
        tally.whole, tally.wholeMs = tally.whole + 1, tally.wholeMs + cost
        tally.reasons[why] = (tally.reasons[why] or 0) + 1
    end
end
-- A kept read, said in the log when even that was slow (an adapter's mark that costs too much).
local function keptScan(widget, snapshot, started, listed, now)
    local finished = clock()
    if finished - started >= SCAN_SLOW_MS then
        H.trace(string.format("slow kept scan %s: widgets %.1f, mark %.1f, total %.1f ms",
            tostring(widget.name), listed - started, finished - listed, finished - started))
    end
    tallied(widget, "kept", finished - started, now)
    return snapshot
end
function H.snapshot()
    if not api().IsAvailable() then return nil, "native UI mappings unavailable" end
    local started = clock()
    walked = 0
    local widget, reason = current()
    local window, imgui = modWindow(widget)
    if window and api().IsKeyboardMode() then
        if not api().CanOwnInput() then return nil, "game window unfocused" end
        local snapshot, details = imgui.inspect(window)
        if not snapshot then return nil, details end
        return snapshot
    end
    local listed, now = clock(), H.time()
    local pressed = settling(now)
    if tally and (not widget or tostring(widget.object) ~= tally.widget) then flushTally() end
    if widget and tostring(widget.object) ~= shownWidget then shownWidget, shownAt = tostring(widget.object), now end
    if widget and followedTwin(widget) then
        padInterfaceSeen = true
        -- The game owns input here; the graph only needs a focused window to be heard in.
        -- IsWindowFocused is a later fork function; an older fork reads regardless.
        if api().IsWindowFocused and not api().IsWindowFocused() then return nil, "game window unfocused" end
        local stands, why = kept(widget, now, pressed)
        if stands then return keptScan(widget, stands, started, listed, now) end
        lastRead = nil
        local adapted, focused, placed
        local snapshot, details = inspect(widget, function(found, bindings)
            adapted = clock()
            -- An adapter that knows its screen's cursor (a model selection) sets focusKey itself.
            if found.focusKey or found.noGameFocus then return end
            found.focusKey, found.focusSource = focusKeyFor(widget.object, found, bindings)
            if found.focusKey then if next(unlistedSeen) then unlistedSeen = {} end
            elseif found.focusSource then
                local source = found.focusSource
                found.focusKey, found.focusSource = unlistedFocus(widget, found, bindings, source)
                -- The game's cursor is on something it draws empty (its navigation anchors, where it
                -- parked after a barter, 2026-12-07): not on the row the graph last said.
                if not found.focusKey then found.focusElsewhere = source end
            end
            focused = clock()
            if found.focusKey then
                local place = gridPlace(widget.object, gameFocus(widget.object))
                for _, entry in ipairs(found.entries) do
                    if entry.key == found.focusKey then entry.position = place or entry.position break end
                end
            end
            placed = clock()
        end)
        local finished = clock()
        if finished - started >= SCAN_SLOW_MS then
            local function span(from, to) return from and to and to - from or 0 end
            H.trace(string.format("slow scan %s: widgets %.1f, adapter %.1f, focus %.1f, place %.1f, total %.1f ms, %d elements",
                tostring(widget.name), listed - started, span(listed, adapted), span(adapted, focused),
                span(focused, placed), finished - started, walked))
        end
        if not snapshot then return nil, details end
        snapshot.follow = true
        remember(widget, snapshot, now, pressed)
        if marked(widget, snapshot) then tallied(widget, why, finished - started, now) end
        return snapshot
    end
    -- A keyboard screen the game put up while the extender still counts the pad is read without
    -- taking keys until the first navigation key (heard 2026-12-03: level-up went over to its
    -- keyboard twin, the graph stood aside and the old pad reader read it).
    local awaitingKeys
    if not api().IsKeyboardMode() then
        if not widget or not padInterfaceSeen or not keyboardInterface() then return nil, "controller input" end
        if api().IsWindowFocused and not api().IsWindowFocused() then return nil, "game window unfocused" end
        awaitingKeys = true
    else
        padInterfaceSeen = false
        if not api().CanOwnInput() then return nil, "game window unfocused" end
    end
    if not widget then return nil, reason end
    local stands, why = kept(widget, now, pressed)
    if stands then
        stands.awaitingKeys = awaitingKeys
        return keptScan(widget, stands, started, listed, now)
    end
    lastRead = nil
    local snapshot, details = inspect(widget)
    local finished = clock()
    if finished - started >= SCAN_SLOW_MS then
        H.trace(string.format("slow scan keyboard %s: widgets %.1f, adapter %.1f, total %.1f ms, %d elements",
            tostring(widget.name), listed - started, finished - listed, finished - started, walked))
    end
    if not snapshot then return nil, details end
    snapshot.awaitingKeys = awaitingKeys
    remember(widget, snapshot, now, pressed)
    if marked(widget, snapshot) then tallied(widget, why, finished - started, now) end
    return snapshot
end

-- Resolve both the owner and its explanation afresh on every Space/follow.
-- In particular, a disabled or virtualized row must never borrow the previous
-- row's preview. Model descriptions are the exact bindings in OptionTemplates;
-- unresolved LocaString parameters must wait for the matching rendered panel.
local openedTooltips = {}
local lastFollowTooltip
local function setTooltipProperty(tip, property, value)
    if api().SetControlValue(tip, property, value) then return true end
    -- Larian's Inline can be a reflected property rather than a DP.
    return pcall(function() tip:SetProperty(property, value) end)
end
-- Each step that can keep a card from opening says so in the log, with the owner's x:Name:
-- "No tooltip" alone left the level-up's spells (2026-12-03, on the pad) without a cause.
-- The reader retries for up to a second, so the same refusal is logged once, not every frame.
local lastRefusal
local function openNativeTooltip(object, tip)
    local function refused(why)
        local line = "tooltip not opened owner=" .. tostring(read(object, "Name")) .. " " .. class(object)
            .. " tip=" .. class(tip) .. ": " .. why
        if line ~= lastRefusal then H.trace(line) end
        lastRefusal = line
        return false
    end
    local inline = class(object):find("Run", 1, true) or class(object):find("Span", 1, true)
        or class(object):find("Inline", 1, true)
    local property = inline and "Inline" or "PlacementTarget"
    local found = api().Read(tip, property)
    if not found then return refused("no " .. property) end
    if not inline and read(tip, "Inline") then
        api().SetControlValue(tip, "IsOpen", false)
        if not setTooltipProperty(tip, "Inline", nil) then return refused("Inline not cleared") end
    end
    local owner = read(tip, property)
    if tostring(owner) ~= tostring(object) then
        if read(tip, "IsOpen") == true then api().SetControlValue(tip, "IsOpen", false) end
        if not setTooltipProperty(tip, property, object) then
            return refused(property .. " not set, held by " .. tostring(read(owner, "Name")))
        end
    elseif read(tip, "IsOpen") ~= true then
        -- Ours already, yet shut again: the game closed what was opened.
        H.trace("tooltip reopened owner=" .. tostring(read(object, "Name")) .. ": closed since the last try")
    end
    if tostring(read(tip, property)) ~= tostring(object) then
        return refused(property .. " reads " .. tostring(read(read(tip, property), "Name")) .. " after setting")
    end
    if not api().SetControlValue(tip, "IsOpen", true) then return refused("IsOpen refused") end
    lastRefusal = nil
    return true
end
local function tooltipOrigin(binding, kind, preview)
    if kind == "document" then return binding.documentControl or binding.control end
    if kind == "control" then return binding.tooltipControl or binding.control end
    return preview
end
function H.clearTooltips()
    local sessions = openedTooltips
    openedTooltips = {}
    if #sessions == 0 then return end
    local widget = current()
    if not widget then return end
    local snapshot, bindings = inspect(widget)
    if not snapshot then return end
    for i = #sessions, 1, -1 do
        local item = sessions[i]
        local binding = bindings[item.key]
        if binding and snapshot.context == item.context then
            local origin = tooltipOrigin(binding, item.kind)
            if not origin and item.kind == "control" and binding.findTooltip then origin = binding.findTooltip() end
            -- The tooltip may have been opened on an element found inside the row
            -- (findTooltip, or H.tooltip's search), or above a line: look for that element there.
            if origin and item.kind == "control" and tostring(origin) ~= item.origin then
                local inner
                pcall(walk, origin, function(object)
                    if inner then return true end
                    if tostring(object) == item.origin then inner = object; return true end
                end, 600, 32)
                inner = inner or above(origin, widget.object, function(object) return tostring(object) == item.origin end)
                origin = inner or origin
            end
            if item.kind == "preview" then
                walk(widget.object, function(object)
                    if tostring(object) == item.origin then origin = object; return true end
                end, 6000, 64)
            end
            if origin and tostring(origin) == item.origin then
                -- Label resolution must match the source that issued the path.
                local closer = _G.TooltipSource.new({ read = read, text = text, visible = visible, children = children,
                    label = binding.tooltipLabel, closeTooltip = function(tip) api().SetControlValue(tip, "IsOpen", false) end }, _G.Tooltips)
                closer.close(origin, item.target, item.tip)
            end
        end
    end
end
function H.tooltip(context, key, target)
    -- A glossary link needs no live control: the reader is discarded on a screen change.
    if target and target.glossary then
        return _G.Glossary and _G.Glossary.page(glossaryEnv, target) or nil
    end
    local widget = current()
    if not widget then return nil end
    local snapshot, bindings = inspect(widget)
    if not snapshot or snapshot.context ~= context then return nil end
    local binding = bindings[key]
    if not binding then return nil end
    if binding.noTooltip then return nil end
    H.blackbox("tooltip", { key = key, screen = widget.name })
    -- Adapters that cannot afford a per-row search on every scan find the tooltip owner here.
    if binding.findTooltip and not binding.tooltipControl then binding.tooltipControl = binding.findTooltip() end
    local title
    for _, entry in ipairs(snapshot.entries) do if entry.key == key then title = entry.label; break end end
    if not title then return nil end
    local pages = _G.Tooltips
    -- An adapter can give the description as a function, read only when it is asked for.
    local description = binding.description
    if type(description) == "function" then description = description() end
    if description and not target
        and not (binding.tooltipControl and read(binding.tooltipControl, "ToolTip")) then
        return pages.page(title, { { text = description } })
    end
    local origin, originKind
    -- On a followed pad screen the game is meant to open the focused card itself. Whether it
    -- did, or the reader had to open or move one, is logged once per request and outcome, so the
    -- screens where waiting alone would be enough can be told from the rest.
    local follow = followedTwin(widget)
    local took
    local function openTooltip(object, tip)
        if follow and not took then
            local owner = read(tip, "PlacementTarget")
            took = "reader opened owner=" .. tostring(read(object, "Name")) .. " " .. class(object)
                .. " card open=" .. tostring(read(tip, "IsOpen") == true)
                .. " on row=" .. tostring(owner ~= nil and tostring(owner) == tostring(object))
                .. (owner ~= nil and tostring(owner) ~= tostring(object)
                    and (" held by " .. tostring(read(owner, "Name"))) or "")
        end
        return openNativeTooltip(object, tip)
    end
    local source = _G.TooltipSource.new({ read = read, text = text, visible = visible, children = children,
        label = binding.tooltipLabel, openTooltip = openTooltip, glossary = glossaryTerm,
        opened = function(path, tip)
            for i = #openedTooltips, 1, -1 do
                if openedTooltips[i].tip == tip then table.remove(openedTooltips, i) end
            end
            if #openedTooltips >= 64 then return end
            openedTooltips[#openedTooltips + 1] = { context = context, key = key, kind = originKind,
                origin = tostring(origin), target = path, tip = tip }
        end }, pages)
    local preview
    if binding.model and not binding.document then
        walk(widget.object, function(object)
            local name = read(object, "Name")
            if (name == "Preview" or name == "PreviewHolder" or name == "SelectedItemDescription")
                and tostring(read(object, "DataContext")) == tostring(binding.model) then
                preview = object
                return true
            end
        end, 6000, 64)
    elseif key == "button/ContinueButton" then
        walk(widget.object, function(object)
            if read(object, "Name") == "CurrentGameInfo" then preview = object; return true end
        end, 6000, 64)
    end
    originKind = target and target.originKind or (binding.document and "document" or "preview")
    origin = tooltipOrigin(binding, originKind, preview)
    local page, reason
    if target then
        if not origin or tostring(origin) ~= target.origin or tostring(binding.model) ~= target.model then return nil end
        page, reason = source.follow(origin, target)
    elseif binding.document then page = source.capture(origin, H.translate("Description", "Description"), nil, true)
    elseif binding.tooltipControl and read(binding.tooltipControl, "ToolTip") then
        origin, originKind = binding.tooltipControl, "control"
        page, reason = source.control(origin, title)
    elseif preview then page = source.capture(preview, title) end
    if not target and not page and not reason and binding.model then
        local blocks = {}
        local function description(model)
            local value = text(read(model, "Description"))
            -- [1] etc. are arguments filled by the game's formatter, not text
            -- we can correctly reconstruct by translating the handle alone.
            return value and not value:find("%[%d+%]") and value or nil
        end
        local raw = read(binding.model, "Description")
        local desc = description(binding.model)
        if desc then blocks[#blocks + 1] = { text = desc } end
        if read(binding.model, "ShowComboItemsDescriptions") == true then
            local items = read(binding.model, "ComboItems")
            if items then
                if #items > 2048 then error("Tooltip choices limit exceeded") end
                for i = 1, #items do
                    local name, detail = text(read(items[i], "Name")), description(items[i])
                    if name then blocks[#blocks + 1] = { text = name } end
                    if detail then blocks[#blocks + 1] = { text = detail } end
                end
            end
        end
        page = pages.page(title, blocks)
        if not page and raw and raw ~= "" then return nil, "pending" end
    end
    if not target and not page and not reason and binding.control then
        origin, originKind = binding.tooltipControl or binding.control, "control"
        page, reason = source.control(origin, title)
    end
    -- The game often hangs the tooltip on an element inside the row: a list item's inner
    -- cell, the StackPanel of a toggle's template (the reactions page's "ask" switch), a
    -- weapon slot's Root grid. Search the row's own control for the first element that has
    -- one (as the inventory's tooltipFinder does). Passive text rows may name the whole page
    -- as their control, so they never search (2026-11-30, "No tooltip" on many panels).
    if not target and not page and not reason and not binding.passive then
        local owner = binding.tooltipControl or binding.control
        if owner and not read(owner, "ToolTip") then
            local inner
            pcall(walk, owner, function(object)
                if inner then return true end
                if object ~= owner and read(object, "ToolTip") ~= nil then inner = object; return true end
            end, 600, 32)
            if inner then
                binding.tooltipControl = inner
                origin, originKind = inner, "control"
                page, reason = source.control(inner, title)
            end
        end
    end
    -- A line of text often sits inside the element that carries its tooltip: a feature row's
    -- Border, an ability's StackPanel (CharacterSheetTemplates_k.xaml; 2026-12-04, the keyboard's
    -- Examine said "No tooltip" on Darkvision). The pointer shows the nearest tooltip above the
    -- element under it, so the reader climbs the same way, never past the screen's root.
    if not target and not page and not reason then
        local owner = binding.tooltipControl or binding.control
        local up = owner and not read(owner, "ToolTip")
            and above(owner, widget.object, function(object) return read(object, "ToolTip") ~= nil end)
        if up then
            binding.tooltipControl = up
            origin, originKind = up, "control"
            page, reason = source.control(up, title)
        end
    end
    if page and origin then
        local function stamp(refs)
            for _, ref in ipairs(refs) do
                ref.target.origin, ref.target.originKind = tostring(origin), originKind
                ref.target.model = tostring(binding.model)
            end
        end
        for _, line in ipairs(page.lines) do stamp(line.refs) end
        stamp(page.refs)
    end
    if follow then
        local outcome = took or (page and "game card read") or ("no card" .. (reason and (": " .. reason) or ""))
        local line = "tooltip follow screen=" .. tostring(widget.name) .. " key=" .. tostring(key) .. " " .. outcome
        if line ~= lastFollowTooltip then lastFollowTooltip = line; H.trace(line) end
    end
    return page, reason
end

function H.perform(context, key, action, direction, large)
    -- What the graph does on the game's screen is a press too: the screen is read whole after it.
    inputAt = H.time()
    local widget = current()
    if type(context) == "string" and context:sub(1, 6) == "imgui/" then
        local window, imgui = modWindow(widget)
        if not window then return false end
        local snapshot, bindings = imgui.inspect(window)
        if not snapshot or snapshot.context ~= context or not bindings[key] then return false end
        H.blackbox("ui", { action = action, key = key, screen = snapshot.key })
        return imgui.perform(bindings[key], action, direction)
    end
    if not widget then return false end
    -- The game performs every press on a screen it drives; a step its own d-pad does not take
    -- (the quick menu's wheel, stepped as the stick turns it) is the reader's.
    if followedTwin(widget) then
        -- Only the BG3Access tab gives the layer entries of its own there, and only "step" and
        -- "use" are the reader's otherwise: anything else is the game's, without a read.
        if action ~= "step" and action ~= "use" and not modView and key ~= MOD_TAB then return false end
        local snapshot, bindings = inspect(widget)
        local binding = snapshot and snapshot.context == context and bindings[key]
        -- An entry of the layer's own (the BG3Access tab on the pad's Options) is the layer's to run.
        if binding and binding.layer then
            H.blackbox("ui", { action = action, key = key, screen = widget.name, direction = type(direction) ~= "table" and direction or nil })
            return binding.layer(action, direction) == true
        end
        -- "use" points a wheel at a slot the d-pad reached, for the game's own A that follows.
        if action ~= "step" and action ~= "use" then return false end
        local run = binding and binding[action]
        if not run then return false end
        H.blackbox("ui", { action = action, key = key, screen = widget.name, direction = direction })
        return run(direction) == true
    end
    local snapshot, bindings = inspect(widget)
    if not snapshot or snapshot.context ~= context then return false end
    local binding = bindings[key]
    if not binding then return false end
    H.blackbox("ui", { action = action, key = key, screen = widget.name, direction = type(direction) ~= "table" and direction or nil })
    -- An entry of the layer's own (the BG3Access tab): its answer, or nil to go on as the game's.
    if binding.layer then
        local done = binding.layer(action, direction)
        if done ~= nil then return done end
    end
    if binding.combat then return combatAdapterFor().perform(binding, action, key) end
    if binding.inventory and not binding.passive then
        local previous = type(direction) == "string" and bindings[direction] or nil
        return inventoryAdapterFor().perform(binding, action,
            previous and (previous.hover or previous.control or previous.container), key)
    end
    if binding.passive then
        if action ~= "focus" then return false end
        local previous = direction and bindings[direction]
        -- Text need not accept native keyboard focus. Still leave the previous
        -- button's hover, so its save preview closes when the graph moves away.
        api().FocusControl(widget.object, binding.control, binding.control,
            previous and (previous.hover or previous.control or previous.container))
        return true
    end
    if binding.run then
        -- A panel's view-model command, bound with its parameter at inspection.
        if action == "focus" then return true end
        if action ~= "activate" or binding.enabled == false then return false end
        return binding.run() == true
    end
    if binding.command then
        -- View-model commands have no control to focus; Enter runs the command.
        if action == "focus" then return true end
        if action ~= "activate" or binding.enabled == false then return false end
        return lootAdapter ~= nil and lootAdapter.execute(binding.owner, binding.command, binding.parameter)
    end
    if binding.journal then
        local previous = type(direction) == "string" and bindings[direction] or nil
        return journalAdapterFor().perform(binding, action,
            previous and (previous.hover or previous.control or previous.container))
    end
    if binding.save or binding.header then
        local previous = type(direction) == "string" and bindings[direction] or nil
        return savesAdapterFor().perform(binding, action,
            previous and (previous.hover or previous.control or previous.container))
    end
    if binding.model and not binding.container and not binding.noRealize then
        if not binding.list or not api().ScrollItemIntoView(binding.list, binding.model) then return false end
        return false, "pending" -- resolve new containers on the next client update
    end
    local control = binding.control
    if action == "focus" then
        -- Native focus selects the settings row, scrolls it into view, and
        -- dispatches the game's hover event on the actual template/control.
        if binding.keybinding and not control then return false, "pending" end
        local previous = direction and bindings[direction]
        if binding.hoverOnly then
            if binding.list and binding.model then api().ScrollItemIntoView(binding.list, binding.model) end
            -- A reply's MouseEnter only highlights it. Native ListBox focus
            -- selects its row; keep focus on the widget and hover the button.
            api().FocusControl(widget.object, nil, binding.hover or control,
                previous and (previous.hover or previous.control or previous.container))
            return true
        end
        if binding.selection then
            -- Native focus on a selector can commit it. Only request its hover;
            -- selection belongs to Enter, through the real dependency property.
            if binding.list then api().ScrollItemIntoView(binding.list, binding.model) end
            api().FocusControl(widget.object, nil, binding.hover or control,
                previous and (previous.hover or previous.control or previous.container))
            return true
        end
        if binding.mouseClick or binding.adjustButtons then
            -- Non-focusable authored Grids still need scrolling and exactly
            -- one hover event. Keep keyboard focus on the widget itself.
            api().FocusControl(widget.object, control, binding.hover or control,
                previous and (previous.hover or previous.control or previous.container))
            return true
        end
        return api().FocusControl(control or binding.container, binding.container,
            binding.hover or control or binding.container,
            previous and (previous.hover or previous.control or previous.container))
    end
    if not control or binding.enabled == false or read(control, "IsEnabled") == false
        or (binding.model and read(binding.model, "Enabled") == false) then return false end
    if action == "activate" then
        if binding.mousePress then return api().PressControl and api().PressControl(control) or false end
        if binding.mouseClick then
            if binding.enabled == false or not api().ClickControl then return false end
            return api().ClickControl(control)
        end
        if binding.selection then return api().SetControlValue(control, "IsSelected", true) end
        if binding.tab then return api().SelectTab(binding.owner, control, binding.tab) end
        return api().Activate(control)
    end
    if action == "adjust" and binding.adjustButtons then
        local button = binding.adjustButtons[direction < 0 and 1 or 2]
        return button and read(button, "IsEnabled") ~= false and api().Activate(button) or false
    end
    if action == "adjust" and (binding.model or binding.slider or binding.choiceCount) then
        -- A list stepped by its selection: an option's ComboItems, or a game list a reader hands
        -- over with its size (the appearance styles; a colour button, with its picker's list).
        local kind = binding.slider and "Slider" or binding.choiceCount and "ComboBox"
            or tostring(read(binding.model, "ListItemType"))
        if kind == "Slider" then
            local value, minimum, maximum = read(control, "Value"), read(control, "Minimum"), read(control, "Maximum")
            local step = read(control, large and "LargeChange" or "SmallChange")
            if type(value) ~= "number" or type(minimum) ~= "number" or type(maximum) ~= "number" then return false end
            -- CCLib_k's CCSliderStyle rounds Maximum/40 and /10 for its steps: on a slider from 0 to 1
            -- both come out 0 and the arrows did nothing. Such a slider is said in whole percent, so
            -- it steps by one percent of its range, or a tenth; a wider slider keeps its own steps.
            if (type(step) ~= "number" or step <= 0) and maximum - minimum <= 1 then
                step = (maximum - minimum) / (large and 10 or 100)
            end
            if type(step) ~= "number" then return false end
            if step <= 0 then return false end
            local nextValue = math.max(minimum, math.min(maximum, value + direction * step))
            return nextValue ~= value and api().SetControlValue(control, "Value", nextValue)
        elseif kind == "ComboBox" then
            local list = binding.choiceList or control
            -- A Noesis collection has no length, only its Count: the reader that knows the list
            -- says its size (choiceCount); an option's items are the extender's arrays.
            local index, count = read(list, "SelectedIndex"), binding.choiceCount
            if not count then
                local items = binding.choiceItems or read(binding.model, "ComboItems")
                count = items and #items
            end
            if type(index) ~= "number" or not count then return false end
            local nextIndex = index + direction
            if nextIndex < 0 or nextIndex >= count then return false end
            return api().SetControlValue(list, "SelectedIndex", nextIndex)
        end
    end
    return false
end

-- Read-only helpers for passive readers (notifications) outside a screen inspection.
function H.ui()
    return { read = read, text = text, visible = visible, renderedText = renderedText,
        walk = walk, class = class, children = children, buttonName = padButton }
end

function H.publish(context, keys, ctrlKeys)
    if ctrlKeys then
        -- An SE build without Ctrl ownership rejects the third argument; keep the screen working.
        local ok, published = pcall(api().SetInputContext, context, keys, ctrlKeys)
        if ok then return published end
    end
    return api().SetInputContext(context, keys)
end
function H.poll() return api().PollInput() end
function H.release() if Ext.Graph then api().ResetInput() end end
-- Pad chords on followed screens (the extender's PadInput). Absent on an older extender; off
-- while the navigation setting "Pad chords" has switched them off.
function H.padAvailable()
    local graph = Ext.Graph
    return graph ~= nil and graph.SetPadContext ~= nil and graph.IsPadEnabled() == true
end
function H.padPublish(context, chords) return api().SetPadContext(context, chords) end
function H.padPoll() return api().PollPad() end
-- A press and release of the game's own button, which the layer held back (Ext.Graph.TapPad).
function H.padTap(button) local graph = api(); return graph.TapPad and graph.TapPad(button) or false end
-- The last d-pad press the game was given, counted (a11y-pad): its number and button. A reader
-- that follows the game says its element again when a press leaves the game's focus in place.
function H.padNavPress()
    local pad = _G.Pad
    return pad and pad.navSerial or 0, pad and pad.navButton
end
function H.padRelease() if Ext.Graph and Ext.Graph.ResetPad then api().ResetPad() end end
-- A value one of the prompts carries: a name padButton gives, held or not.
-- The names are built once per language: one hold line translated tells whether it changed.
local padNames, padNamesFor
function H.isPadButton(value)
    if type(value) ~= "string" then return false end
    local language = H.format("PadHold", "hold %s", "")
    if padNamesFor ~= language then
        padNames, padNamesFor = {}, language
        for event in pairs(EVENT_BUTTON) do
            local name = padButton(event)
            padNames[name], padNames[H.format("PadHold", "hold %s", name)] = true, true
        end
    end
    return padNames[value] == true
end
function H.subscribe(fn) return Ext.Events.Tick:Subscribe(fn) end
function H.unsubscribe(id) Ext.Events.Tick:Unsubscribe(id) end
function H.time() return Ext.Utils.MonotonicTime() end
function H.translate(key, fallback) return _G.Lang and _G.Lang.t(key, fallback) or fallback or key end
function H.format(key, fallback, ...)
    return _G.Lang and _G.Lang.f(key, fallback, ...) or string.format(fallback, ...)
end
function H.speak(line, interrupt)
    local clean = _G.A11y and _G.A11y.unmarkup
    line = clean and clean(line) or line
    if line and line ~= "" then return _G.A11y.say(line, interrupt) end
end
-- Black box (2026-11-27, after a crash with corrupted memory in two threads): the actions the
-- layer performed on the game, in the layer's log (a11y-log, channel blackbox), written at once
-- on every entry so the file survives a crash and shows what ran just before it. Until
-- 2026-12-09 blackbox.json kept the last 120 and was rewritten whole on every entry.
function H.blackbox(kind, detail)
    local entry = {}
    if type(detail) == "table" then
        for k, v in pairs(detail) do
            if type(v) ~= "table" and type(v) ~= "userdata" and type(v) ~= "function" then entry[k] = v end
        end
    elseif detail ~= nil then entry.detail = tostring(detail) end
    if (kind == "attach" or kind == "detach") and _G.Playtest then
        _G.Playtest.record("screen", { state = kind, screen = entry.screen, reason = entry.reason, entries = entry.entries })
    end
    if _G.Log then _G.Log.channel("blackbox", { immediate = true }).record(tostring(kind), entry) end
end

-- A count kept across reloads in Script Extender/A11y/<file>: per entry the count, the first
-- and last time, and the first example given.
local tallies = {}
local function tally(file, what, example)
    local store = tallies[file]
    if not store then
        local ok, saved = pcall(function() return Ext.Json.Parse(Ext.IO.LoadFile("A11y/" .. file) or "") end)
        store = ok and type(saved) == "table" and saved or {}
        tallies[file] = store
    end
    local okDate, stamp = pcall(function() return os.date("%Y-%m-%d %H:%M:%S") end)
    if not okDate or type(stamp) ~= "string" then stamp = "t+" .. tostring(math.floor(Ext.Utils.MonotonicTime() / 1000)) .. "s" end
    local entry = store[what]
    if entry then entry.count, entry.last = (entry.count or 0) + 1, stamp
    else store[what] = { count = 1, first = stamp, last = stamp, example = example } end
    Ext.IO.SaveFile("A11y/" .. file, Ext.Json.Stringify(store))
end
-- Screens the navigator had to give back to the game (graph-issues.json).
function H.recordIssue(reason)
    tally("graph-issues.json", reason)
    Ext.Utils.PrintError("[graph] screen not readable: " .. tostring(reason))
end
-- What the graph does not know yet on the pad (graph-gaps.json), kept as recordIssue keeps its
-- screens: a focus target no adapter lists, a stop an adapter splits in two. The screen is
-- still read, so this is a note for whoever teaches the adapter, not an error.
function H.recordGap(what, example)
    tally("graph-gaps.json", what, example)
    H.trace("gap: " .. tostring(what) .. (example and (" (" .. tostring(example) .. ")") or ""))
end
function H.log(message)
    Ext.Utils.PrintError("[graph] " .. tostring(message))
    -- A refused press is the journal's "activate" event already, not an error.
    if _G.Playtest and not tostring(message):find("^Action unavailable") then _G.Playtest.error("graph", message) end
end
-- The live test's journal (a11y-playtest); a no-op when the module is not loaded.
function H.playtest(kind, detail)
    if _G.Playtest then _G.Playtest.record(kind, detail) end
end
-- The graph's trace in the layer's log (a11y-log, channel graph, and the extender log); printed
-- alone without it.
function H.trace(message)
    if _G.Log then _G.Log.channel("graph", { console = true }).line(tostring(message)); return end
    Ext.Utils.Print("[graph] " .. tostring(message))
end
return H
