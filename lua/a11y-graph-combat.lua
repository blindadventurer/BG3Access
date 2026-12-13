-- The combat HUD on Tab (docs/combat.md): a graph screen over the always-present HotBar widget
-- (gui::DCHotBar), opened by the world's Tab and closed by Escape or by readying an action.
-- Stops follow the bar left to right: Character, Weapons, Actions (a zone per bar section,
-- Ctrl+Up/Down), Resources, Reactions, Sections (tabs), Turn and rest, Bar options, Turn order.
-- Controls, commands and labels: HotBar.xaml and docs/combat.md "The game's action bar".
--
-- Facts (live 2026-11-20, docs/combat.md "Data and commands"):
--   CurrentPlayer.SelectedCharacter.PlayerCharacterProperties.KeyboardHotBars[]: HotBarType,
--   SlotList[] of ls.VMHotBarSlot (CanUse, HotKey, SlotType, Content). Content is
--   ls.VMCharacterAction (Name, MainCost, CostSummary[], TargetingType, PrototypeID,
--   SpellSlotLevel, SpellUpcast[], IsConcentrationSpell, Description) or, for SlotType Item,
--   ls.VMItem (Name, Count, Description).
--   DataContext.UseSlotCommand(slot) readies the slot as a click does; with an ls.VMUpcast from
--   SpellUpcast[] it readies that slot level (ref/bg3 Game/Hotbar.lua, 2026-09-24).
local M = {}
M.WIDGETS = { HotBar = true }
-- The pad's action radial (ActionRadials.xaml, x:Name ActionRadials, ContextName HotBar): the
-- game drives it with the stick and the bumpers; the graph follows the slot under the stick.
-- The pad's two other wheels are followed the same way:
--   ShortcutsMenu_c.xaml   x:Name shortcutsMenu, ContextName GameMenu: the quick menu on the
--                          view button. ls:Radial MenuRadial holds one LSRadialListItem per
--                          panel, named only by its Tag (CharacterSheet, SpellBook, ...); its
--                          SelectedItem is the one under the stick, null at rest. The game writes
--                          that item's caption and description into ActionTitle and Description
--                          (ExtraInfo under a long rest: the supplies it needs and has), and its
--                          prompts sit in ButtonHintContainer.
--   SelectionFlyOut_c.xaml ContextName SelectionFlyOut: the variants of a spell or item the
--                          radial opens (Chromatic Orb's elements). DataContext
--                          ObjectCollectionList, groups with a Title and ObjectCollection of
--                          ls:VMHotBarSlot; OptionsContainer.LocalFocus is the variant the
--                          game is on, A uses it, B closes. It opens over the radial (rank 5).
M.CONTROLLER = { ActionRadials = true, shortcutsMenu = true, SelectionFlyOut_c = 5 }
-- The quick menu's items by Tag, with the caption the game shows for each (ShortcutsMenu_c.xaml
-- triggers on MenuRadial.SelectedItem.Tag), for the items the stick is not on.
local QUICK_MENU = { CharacterSheet = "hf76cbcb4g83ddg49d3gb01cgd00359f84713", SpellBook = "h15329947gc691g4323gac0fge3fbcecb92d9",
    TadPoles = "h7a19c42bg552dg402bgb667g74e9631417d1", Journal = "hb4bac393g5295g4e80g8dacge61e914d2313",
    CombatLog = "hf8bb283fg341bg41d6g8b83gd5e3f7a0a2a1", LongRest = "h54a9edbag9cf2g4f2egb188g1431d56c3159",
    Camp = "hc7281314gd545g490fgbfc8g1be95db0df3b", ShortRest = "h1b6123cege971g4469gbb07g7b5fbf925563",
    FTB = "h4be39006g604dg47cbg98c4g6cb5238b645d", Map = "h7c93a57bga2c1g42f2gaf44g494414ff2f56",
    Waypoints = "h4dd789bfg24f5g40f6gadccg5a6e39287311", Alchemy = "h61f2ae78g6fdag424dg8317g529da326f53c" }
-- Its prompts; QuickLoad is held, its event on the glyph only.
local QUICK_PROMPTS = { MenuButton = true, QuickSave = true, QuickLoad = "UIMessageBoxX", PingButton = true, CancelButton = true }
M.open = false
M.expanded = {}
-- The variants deck (HotBar.xaml IsShowingAContainerWithVariants): a click on a spell with
-- variants (Knowledge of the Ages, Chromatic Orb) readies nothing; the game shows its variants
-- in the SingleHotBar where the actions were. The bar stays open and the cursor lands on the
-- first variant (landing); the deck's close button, on Escape, brings the cursor back to the
-- spell it came from (returning). Each holds the slot's key until the cursor has landed.
M.landing, M.returning = nil, nil
local AREA = { Zone = true, Cone = true, Wall = true, Cylinder = true, Storm = true }
local SELF = { Shout = true }
local POINT = { Teleportation = true, Throw = true, Projectile_Point = true }

-- Game strings (HotBar.xaml): section tabs and the tooltips of icon-only buttons.
local TAB = { CommonHotBar = "haf48b625gb2f0g449egb3aegfddfa1be81c2", ItemHotBar = "h9dc5cd87g62b9g452ag8b97gdb226aa037d8",
    PassivesHotBar = "hccb74959ga789g46f6g8cc2g73edf1536b6a", CustomHotBar = "he8bcb230g4306g4c9cg9e7eg60623c783f61" }
-- The class icon's own tooltip is the ToggleInventory input event (caption and key); the
-- portrait beside it carries h6f500b99 ("Double-click to centre the camera"), which the icon
-- once said by mistake (heard 2026-12-13). The level-up button's text is its own TextBlock.
local TIP = { HotBarLevelUpButton = "he3ccedd0gceaeg4b1fg8e74g9dfc6da58cd2", LightSourceToggle = "h2e31637bgc0b9g498cg86fbg63290f36759d",
    ShortRestItem = "h199b711fg12f1g49c1ga68dg576a864a1fc2", LongRestItem = "h54a9edbag9cf2g4f2egb188g1431d56c3159",
    GoToCampItem = "hc7281314gd545g490fgbfc8g1be95db0df3b", LockHotbarButton = "h6fed2e67g5cc1g4834gaf05ga5c1af5ede0c",
    IncreaseHotbarRowsButton = "ha8ff798ag50e4g49f7g9d0bg4a22f0e6ed13", DecreaseHotbarRowsButton = "h51c66f89g3ffcg460egb9c2gb93afd73558e",
    Cantrips = "h7d02199dg44ecg4a1egbcacg9cc1cec197b3" }
-- Named controls whose visibility and IsEnabled the screen follows (the game hides what does
-- not apply, e.g. End turn out of combat).
local NAMED = { ClassIcon = true, HotBarLevelUpButton = true, MeleeWeapon = true, RangedWeapon = true, MeleeToggle = true, RangedToggle = true,
    DualWieldToggle = true, LightSourceToggle = true, CantripResourceButton = true,
    EndTurnButton = true, CancelEndTurnButton = true, FleeButton = true, EnterFTBButton = true, ExitFTBButton = true,
    ShortRestItem = true, LongRestItem = true, GoToCampItem = true, LockHotbarButton = true,
    IncreaseHotbarRowsButton = true, DecreaseHotbarRowsButton = true,
    HotbarDeckButton_Common = true, HotbarDeckButton_Class = true, HotbarDeckButton_Items = true,
    HotbarDeckButton_Passives = true, HotbarDeckButton_Custom = true, ReactionsLineBtn = true, ActionResourcesList = true,
    CloseFilterBtn = true }

function M.keyboard(widget) return M.open == true and M.WIDGETS[widget.name] == true end

function M.new(ui)
    local read = ui.read
    local G = {}
    local function T(key, fallback) return ui.translate(key, fallback) end
    local function F(key, fallback, ...) return ui.format(key, fallback, ...) end
    local function list(object, name)
        local collection = object and read(object, name)
        local out = {}
        if not collection then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 1024 then error("Combat HUD list limit exceeded") end
        for i = 1, count do
            local value = collection[i]
            if value ~= nil then out[#out + 1] = value end
        end
        return out
    end
    local function enum(value) return value ~= nil and tostring(value):match("([%w_]+)$") or nil end
    local function plain(value)
        local t = ui.text(value)
        if t and not t:find("%[%d+%]") then return t end
    end

    -- A bar's name as the game's bar tabs give it (HotBar.xaml): the class's name for the class
    -- bar, the tab's for the others. Shared by the keyboard bar's zones and the pad's radial
    -- pages (ControllerHotBars, the same HotBarType).
    local function barName(kind, character)
        if kind == "ClassHotBar" then
            local classes = list(read(character, "Stats"), "ClassList")
            return classes[1] and plain(read(classes[1], "ClassDisplayName")) or nil
        end
        if kind == "FixedSideBar" then kind = "CommonHotBar" end
        return TAB[kind] and plain(TAB[kind]) or nil
    end

    local function costText(content)
        local cost = enum(read(content, "MainCost"))
        if cost == "Action" or cost == "ActionPoint" then return T("CombatCostAction", "action") end
        if cost == "BonusAction" or cost == "BonusActionPoint" then return T("CombatCostBonus", "bonus action") end
        if cost == "Reaction" or cost == "ReactionActionPoint" then return T("CombatCostReaction", "reaction") end
        return nil
    end
    local function targetingText(content)
        local kind = enum(read(content, "TargetingType"))
        if not kind then return nil end
        if SELF[kind] then return T("CombatTargetsSelf", "self") end
        if AREA[kind] then return T("CombatTargetsArea", "area") end
        if POINT[kind] then return T("CombatTargetsPoint", "targets a point") end
        return T("CombatTargetsCreature", "targets a creature")
    end
    -- What the slot lacks, from its own cost list: Value is what is left, MaxValue the cost.
    local function shortfall(content)
        local missing = {}
        for _, cost in ipairs(list(content, "CostSummary")) do
            local have, need = tonumber(read(cost, "Value")), tonumber(read(cost, "MaxValue"))
            if have and need and have < need then
                missing[#missing + 1] = plain(read(cost, "Name")) or enum(read(cost, "TypeId")) or "?"
            end
        end
        return #missing > 0 and F("CombatNeeds", "needs %s", table.concat(missing, ", ")) or nil
    end

    -- One slot phrase for the bar, the radial and the fly-out. The radial once said a shorter
    -- one, for a stick that passes many slots in a second; but each slot's speech cuts off the
    -- one before, so the wheel says what the keyboard says.
    local function slotLabel(slot, content, item)
        local parts = {}
        local usable = read(slot, "CanUse") == true
        if not usable then parts[#parts + 1] = T("CombatUnavailable", "unavailable") end
        parts[#parts + 1] = plain(read(content, "Name")) or T("CombatAction", "action")
        if not usable then parts[#parts + 1] = not item and shortfall(content) or nil end
        if item then
            local count = tonumber(read(content, "Count"))
            if count and count > 1 then parts[#parts + 1] = F("CombatQuantity", "%s left", count) end
        else
            parts[#parts + 1] = costText(content)
            local level = tonumber(read(content, "SpellSlotLevel"))
            if level and level > 0 then parts[#parts + 1] = F("CombatSpellLevel", "level %s spell", level) end
            parts[#parts + 1] = targetingText(content)
            if read(content, "IsConcentrationSpell") == true then parts[#parts + 1] = T("CombatConcentration", "concentration") end
            if #list(content, "SpellUpcast") > 1 then parts[#parts + 1] = T("CombatHasLevels", "has higher levels") end
        end
        local key = read(slot, "HotKey")
        local keyText = key ~= nil and tostring(key) or ""
        if keyText ~= "" and keyText ~= "nil" and not keyText:find("^ResStr_") then parts[#parts + 1] = F("CombatKey", "key %s", keyText) end
        local out = {}
        for _, p in ipairs(parts) do if p and p ~= "" then out[#out + 1] = p end end
        return table.concat(out, ", "), usable
    end

    local function description(content)
        return plain(read(content, "Description")) or plain(read(content, "ShortDescription"))
    end

    -- The radial page in play: HotBarList.Tag is the page the stick last moved on, and its
    -- ItemsSource the twelve slots its wheel draws (PreloadedActionRadials_c.xaml, HotBarRadial).
    -- ActionRadials.Tag is the slot under the stick (LocalFocus.DataContext), nil at rest.
    -- ActionButton is the panel beside the wheel that describes what the stick points at (name,
    -- description, why it cannot be used): the radial's tooltip, which the reader opens.
    local RADIAL_STOP = { HotBarRadial = true, SingleBar = true }
    local function radialParts(root)
        local found, panel
        if ui.walk then
            pcall(ui.walk, root, function(object)
                if found and panel then return true end
                local name = read(object, "Name")
                if name == "HotBarList" then found = found or object; return true end
                if name == "ActionButton" then panel = panel or object; return true end
                if RADIAL_STOP[name] then return true end
            end, 3000, 24)
        end
        return found, panel
    end
    -- The stick passes between slots through a moment with nothing under it (Tag nil); the radial
    -- is still open, so the last slot stands until the next one, rather than the screen closing
    -- and opening again ("Radial menu" before every slot, heard 2026-12-03). What stands is the
    -- reading already made: the game frees the slot the stick left, and reading it again failed
    -- ("BaseComponent whose lifetime has expired", every slot of the fight on 2026-12-03), which
    -- detached the screen just the same. Only for a moment, so a radial opened again later does
    -- not start on the slot it was closed on.
    local HOLD_LAST = 1500
    local lastReading = {}
    local function clock() return ui.time and tonumber(ui.time()) or 0 end
    local radialTrace
    local function inspectRadial(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local pointed = read(root, "Tag")
        if not pointed and lastReading.root == tostring(root) and clock() - lastReading.at <= HOLD_LAST then
            return lastReading.snapshot, lastReading.bindings
        end
        local hotBarList, panel = radialParts(root)
        local page = hotBarList and read(hotBarList, "Tag")
        local slots = page and list(page, "ItemsSource") or {}
        -- The page's own wheel (HotBarRadial in the ls.PageView), its twelve LSRadialListItems in
        -- the wheel's order, each one's DataContext the slot. Live 2026-12-12 the page's
        -- ItemsSource read as no list, and only the slot under the stick was known; the wheel's
        -- items are what it draws, so they stand in, and they are what the d-pad points at.
        local wheel, wheelItems = nil, {}
        if page and ui.walk then
            pcall(ui.walk, page, function(object)
                if wheel then return true end
                if read(object, "Name") == "HotBarRadial" then wheel = object; return true end
            end, 600, 30)
        end
        if wheel then
            local seenItem = {}
            pcall(ui.walk, wheel, function(object)
                if object ~= wheel and tostring(object.Type or ""):find("RadialListItem", 1, true) then
                    if not seenItem[tostring(object)] then
                        seenItem[tostring(object)] = true
                        wheelItems[#wheelItems + 1] = read(object, "DataContext") or false
                    end
                    return true
                end
            end, 2000, 12)
        end
        local fromWheel = #slots <= 1 and #wheelItems > 1
        if fromWheel then slots = wheelItems end
        -- Else the page the list has selected, as the keyboard bar reads a bar (SlotList).
        local selected = #slots == 0 and hotBarList and read(hotBarList, "SelectedItem") or nil
        if selected then slots = list(selected, "SlotList") end
        if #slots == 0 and pointed then slots = { pointed } end
        -- The stick's slot is a radial item; the model behind it is its DataContext.
        local pointedModel = pointed and read(pointed, "DataContext")
        local function isPointed(slot)
            return pointed ~= nil and (tostring(slot) == tostring(pointed)
                or pointedModel ~= nil and tostring(slot) == tostring(pointedModel))
        end
        -- Which of these the live radial has: the page is not found yet (one slot, no "of 12").
        local seen = tostring(hotBarList ~= nil) .. "/" .. tostring(page ~= nil) .. "/" .. #slots .. "/" .. tostring(panel ~= nil)
        if seen ~= radialTrace and ui.trace then
            radialTrace = seen
            ui.trace("radial list=" .. tostring(hotBarList ~= nil) .. " page=" .. tostring(page ~= nil)
                .. " selectedItem=" .. tostring(hotBarList and read(hotBarList, "SelectedItem") ~= nil)
                .. " slots=" .. #slots .. " panel=" .. tostring(panel ~= nil)
                .. " selected=" .. tostring(hotBarList and read(hotBarList, "SelectedIndex")))
        end
        -- Titled by its page, the bar the shoulder buttons turn to ("Common", the class's name,
        -- "Items"), with its place among them. Not "Radial menu": the game plays its own sound
        -- on opening, and the words came before every slot of a fight (115 times, 2026-12-05).
        local bars = hotBarList and list(hotBarList, "ItemsSource") or {}
        local index = tonumber(hotBarList and read(hotBarList, "SelectedIndex"))
        local bar = index and bars[index + 1]
        local character = read(read(model, "CurrentPlayer"), "SelectedCharacter")
        local parts = { bar and barName(enum(read(bar, "HotBarType")), character) or nil }
        if index and index >= 0 and #bars > 1 and index < #bars then
            parts[#parts + 1] = F("CombatRadialPage", "page %s of %s", index + 1, #bars)
        end
        local snapshot = { key = "CombatRadial", title = #parts > 0 and table.concat(parts, ", ") or nil, entries = {},
            back = "close", context = "CombatRadial:" .. tostring(root) .. ":" .. tostring(page), noGameFocus = true }
        local bindings = {}
        -- The d-pad walks the page's slots with the graph's own cursor (the wheel lets go of a
        -- slot set while the stick is centred: SelectedIndex set by the reader was back at -1
        -- within ten frames, live 2026-12-12), and A on a slot reached so points the wheel at it
        -- and hands the press to the game, whose own A uses what the wheel points at.
        if wheel then snapshot.padBrowse, snapshot.padUse = "slots", true end
        for i, slot in ipairs(slots) do
            local content = slot and read(slot, "Content")
            local row = { key = "radial/" .. i, role = "Button", enabled = true, stop = wheel and "slots" or nil }
            local binding = { slot = slot, model = slot, combat = true, passive = true }
            if wheel and slot then
                -- The game's A on the wheel is the hidden LSButton UseSlotBinding: the widget's
                -- UseSlotCommand with ActionRadials.Tag, the slot under the stick, which is nil
                -- with the stick centred (PreloadedActionRadials_c.xaml). Tapping A after setting
                -- SelectedIndex did nothing live (2026-12-12): the same command is run with the
                -- slot the d-pad reached, as the keyboard bar runs it with its slot.
                binding.use = function()
                    local command = read(model, "UseSlotCommand")
                    if not command then return false end
                    local ok = pcall(function() command:Execute(slot) end)
                    if not ok and ui.trace then ui.trace("radial use failed: " .. tostring(slot)) end
                    return ok
                end
            end
            -- The wheel's empty slots are left out: the game marks one under the stick by its
            -- sound, and the d-pad has none to step over.
            if fromWheel and not content then row = nil
            elseif content then
                local item = enum(read(slot, "SlotType")) == "Item"
                local label, usable = slotLabel(slot, content, item)
                row.label = label
                binding.usable = usable
                if panel and isPointed(slot) then
                    binding.document, binding.documentControl = true, panel
                    -- Back pins it, as R3 does (the radial's PinTooltipBinding, UIShowInfo):
                    -- the pinned tooltip stays when the stick is let go and reads line by line.
                    snapshot.padPin = "RIGHTSTICK"
                else binding.description = description(content) end
            else
                -- An empty slot says nothing: the game's own sound marks it (2026-12-06, the user).
                row.label = ""
            end
            -- A goes to the game here; the host learns what it readies (CombatHost.armed).
            local function pointedAt()
                local host = content and _G.WorldUI and _G.WorldUI.combatHost
                if host then host.radialPointed(tostring(read(content, "PrototypeID") or ""), plain(read(content, "Name"))) end
            end
            if row then
                snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
                if isPointed(slot) then
                    snapshot.focusKey = row.key
                    pointedAt()
                end
                if binding.use then
                    local run = binding.use
                    binding.use = function()
                        pointedAt()
                        return run()
                    end
                end
            end
        end
        if #snapshot.entries == 0 then return nil, "radial empty" end
        snapshot.focusSource = "ActionRadials.Tag"
        if pointed then
            lastReading = { root = tostring(root), at = clock(), snapshot = snapshot, bindings = bindings }
        end
        return snapshot, bindings
    end

    -- A named control near the root, and what its TextBlock or its TextBlocks say.
    local function named(root, wanted, cap)
        local found = {}
        if ui.walk then
            pcall(ui.walk, root, function(object)
                local name = read(object, "Name")
                if name and wanted[name] and not found[name] then found[name] = object end
            end, cap or 4000, 32)
        end
        return found
    end
    local function said(object)
        if not object then return nil end
        local t = plain(read(object, "Text"))
        if t then return t end
        local out = {}
        if ui.walk then
            pcall(ui.walk, object, function(child)
                local s = plain(read(child, "Text"))
                if s then out[#out + 1] = s; return true end
            end, 200, 12)
        end
        return #out > 0 and table.concat(out, " ") or nil
    end
    -- The quick menu: the item under the stick, captioned as the game captions it, and the
    -- others by their Tag. Like the radial, the last item stands for a moment while the stick
    -- is at rest.
    local lastQuick = {}
    local function inspectQuickMenu(widget)
        local root = widget.object
        local parts = named(root, { MenuRadial = true, ActionTitle = true, Description = true, ExtraInfo = true,
            SaveLoadErrors = true, ButtonHintContainer = true })
        local radial = parts.MenuRadial
        if not radial then return nil, "quick menu opening" end
        local items = {}
        pcall(ui.walk, radial, function(object)
            if object ~= radial and tostring(object.Type or ""):find("RadialListItem", 1, true) then
                items[#items + 1] = object; return true
            end
        end, 2000, 16)
        if #items == 0 then return nil, "quick menu empty" end
        local pointed = read(radial, "SelectedItem")
        if pointed then lastQuick = { root = tostring(root), item = tostring(pointed), at = clock() }
        elseif lastQuick.root == tostring(root) and clock() - lastQuick.at <= HOLD_LAST then pointed = lastQuick.item end
        local snapshot = { key = "QuickMenu", title = T("QuickMenu", "Quick menu"), entries = {}, back = "close",
            context = "QuickMenu:" .. tostring(root), noGameFocus = true, focusSource = "MenuRadial.SelectedItem",
            stopTitles = { actions = T("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") } }
        local bindings = {}
        -- The d-pad steps the wheel (the player's wish 2026-12-12: holding the stick on an item
        -- until A is pressed is hard by ear). The wheel's SelectedIndex is what the stick sets;
        -- set here, the game keeps it (measured: two seconds unchanged with the stick centred),
        -- and its own A opens the item as after the stick. Items are in index order.
        snapshot.padStep = "quick/step"
        bindings["quick/step"] = { combat = true, passive = true, step = function(direction)
            local index = read(radial, "SelectedIndex")
            if type(index) ~= "number" or index < 0 then
                index = nil
                for i, item in ipairs(items) do
                    if pointed ~= nil and tostring(item) == tostring(pointed) then index = i - 1 end
                end
            end
            if index == nil then index = direction > 0 and 0 or #items - 1
            else index = (index + direction) % #items end
            return ui.select ~= nil and ui.select(radial, index) == true
        end }
        for i, item in ipairs(items) do
            local tag = tostring(read(item, "Tag") or i)
            local here = pointed ~= nil and tostring(item) == tostring(pointed)
            -- The Tag is the game's internal name ("FTB"): never spoken, so an item with no
            -- caption and no known Tag is left out.
            local label = here and said(parts.ActionTitle) or (QUICK_MENU[tag] and plain(QUICK_MENU[tag])) or nil
            if label then
                local row = { key = "quick/" .. tag, label = label, role = "Button", stop = "menu",
                    enabled = read(item, "IsEnabled") ~= false }
                local binding = { control = item, passive = true }
                if here then
                    local about = {}
                    for _, part in ipairs({ parts.Description, parts.ExtraInfo, parts.SaveLoadErrors }) do
                        about[#about + 1] = said(part)
                    end
                    binding.description = #about > 0 and table.concat(about, ". ") or nil
                    snapshot.focusKey = row.key
                end
                snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            end
        end
        if parts.ButtonHintContainer then
            pcall(ui.walk, parts.ButtonHintContainer, function(object)
                local id = read(object, "Name")
                local held = QUICK_PROMPTS[id]
                if not held or not tostring(object.Type or ""):find("Button", 1, true) then return end
                local label = plain(read(object, "Tag"))
                if label then
                    local pad = ui.promptValue(object, type(held) == "string" and held or nil)
                    local row = { key = "button/" .. id, label = label, value = pad, stop = "actions",
                        enabled = read(object, "IsEnabled") ~= false }
                    snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, { control = object, passive = true }
                end
                return true
            end, 400, 12)
        end
        return snapshot, bindings
    end
    -- The variants fly-out: each group's slots as the bar says a slot, on the variant the game is on.
    local function inspectFlyOut(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local groups = model and list(model, "ObjectCollectionList") or {}
        local parent = model and read(model, "ParentControl")
        local parentSlot = parent and read(parent, "DataContext")
        local parentContent = parentSlot and read(parentSlot, "Content")
        local options = named(root, { OptionsContainer = true }, 2000).OptionsContainer
        local focus = options and read(options, "LocalFocus")
        local focusModel = focus and read(focus, "DataContext")
        local snapshot = { key = "CombatFlyOut", entries = {}, back = "close", stopTitles = {},
            title = plain(parentContent and read(parentContent, "Name")) or T("CombatVariants", "Variants"),
            context = "CombatFlyOut:" .. tostring(root) .. ":" .. tostring(model) }
        local bindings = {}
        for g, group in ipairs(groups) do
            local stop = "group/" .. g
            snapshot.stopTitles[stop] = plain(read(group, "Title"))
            for i, slot in ipairs(list(group, "ObjectCollection")) do
                local content = read(slot, "Content")
                local row = { key = "variant/" .. g .. "/" .. i, role = "Button", stop = stop, enabled = true }
                if content then
                    local label, usable = slotLabel(slot, content, enum(read(slot, "SlotType")) == "Item")
                    row.label = label
                    bindings[row.key] = { model = slot, passive = true, usable = usable, description = description(content) }
                else
                    row.label = T("CombatEmptySlot", "empty")
                    bindings[row.key] = { model = slot, passive = true }
                end
                snapshot.entries[#snapshot.entries + 1] = row
                if focusModel and tostring(focusModel) == tostring(slot) then
                    snapshot.focusKey, snapshot.focusSource = row.key, "OptionsContainer.LocalFocus"
                end
            end
        end
        if #snapshot.entries == 0 then return nil, "fly-out opening" end
        return snapshot, bindings
    end

    -- The bar's mark for the host's refresh rule (a11y-graph-host H.snapshot): what changes on the
    -- bar without a key, read from the view model and the combat layer, never from the tree. The
    -- model is read from the live widget the host hands in, never kept from the read that made the
    -- mark: the extender ends every game object's lifetime when the tick that fetched it returns,
    -- and touching a kept one fails ("FrameworkElement whose lifetime has expired", 2026-12-09:
    -- the bar kept its named controls between ticks and every read of it failed). Its
    -- character, deck and switches; resources and movement left, from the bar's preview and the
    -- character's own (so an action spent is heard at the next scan); the fight, the turn, who
    -- acts, and the turn order's length, health and who acts now (so a turn passing is heard at
    -- once). Left to the one-second reread: a slot's own state alone (a cooldown, a count), the
    -- reactions' switches and a caption. nil while a resource filter is on: the filtered bar
    -- (SingleHotBar) is read whole on every scan, unchanged, while a crash there is looked into.
    local function barMark(model, combat)
        if (plain(read(model, "CurrentSingleHotbarFilter")) or "") ~= "" then return nil end
        local player = read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        local pcp = character and read(character, "PlayerCharacterProperties")
        local uiData = player and read(player, "UIData")
        local parts = { tostring(read(character, "EntityUUID")), tostring(enum(read(read(model, "CurrentShownDeck"), "HotBarType"))),
            tostring(read(model, "IsShowingPassivesDeck")), tostring(read(model, "IsShowingCustomDeck")),
            tostring(read(pcp, "HasRangedSetActive")), tostring(read(pcp, "IsDualWieldingToggledOn")), tostring(read(pcp, "HotBarUnlocked")) }
        local move = read(uiData, "MovementResourceCostPreview")
        parts[#parts + 1] = tostring(read(move, "Value") or read(read(move, "ActionResource"), "Value"))
        for _, r in ipairs(list(uiData, "ActionResourcesCostPreview")) do
            parts[#parts + 1] = tostring(read(r, "Value") or read(read(r, "ActionResource"), "Value")) .. "/" .. tostring(read(r, "MaxValue"))
        end
        local state = combat and combat.state and combat.state()
        if state then
            local actor, res = state.actor or {}, state.resources or {}
            parts[#parts + 1] = table.concat({ tostring(state.inCombat), tostring(state.myTurn), tostring(state.endTurnRequested),
                tostring(actor.health and actor.health.hp), table.concat(state.acting or {}, ","),
                tostring(res.action), tostring(res.bonus), tostring(res.reaction), tostring(res.movement) }, ";")
            if state.inCombat and combat.order then
                local order = combat.order()
                parts[#parts + 1] = tostring(#order)
                for _, who in ipairs(order) do
                    parts[#parts + 1] = tostring(who.name) .. ":" .. tostring(who.health and who.health.hp) .. ":" .. tostring(who.current)
                end
            end
        end
        return table.concat(parts, "|")
    end

    function G.inspect(widget)
        local root = widget.object
        local rootName = read(root, "Name")
        if rootName == "ActionRadials" then return inspectRadial(widget) end
        if rootName == "shortcutsMenu" then return inspectQuickMenu(widget) end
        if rootName == "SelectionFlyOut_c" then return inspectFlyOut(widget) end
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        local pcp = character and read(character, "PlayerCharacterProperties")
        if not pcp then return nil, "action bar unavailable" end
        local uiData = read(player, "UIData")
        local combat = _G.WorldUI and _G.WorldUI.combatHost
        local snapshot = { key = "CombatHud", title = T("CombatHudTitle", "Action bar"), entries = {}, back = "close",
            stopTitles = { character = T("CombatHudCharacter", "Character"), weapons = T("CombatHudWeapons", "Weapons"),
                actions = T("CombatHudActions", "Actions"), resources = T("CombatHudResources", "Resources"),
                reactions = T("CombatHudReactions", "Reactions"), sections = T("CombatHudSections", "Sections"),
                turn = T("CombatHudTurn", "Turn and rest"), options = T("CombatHudOptions", "Bar options"),
                order = T("CombatHudOrder", "Turn order") },
            regionTitles = {},
            context = "CombatHud:" .. tostring(root) .. ":" .. tostring(read(character, "EntityUUID")),
            initialKey = nil }
        local bindings, used = {}, {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = row.role == "TickBox"
            if row.enabled == nil then row.enabled = true end
            -- Enter presses a row only when it says so (a11y-graph-nav): every row with a
            -- command does. Without this the sections, resources, reactions and turn buttons
            -- ran on a direct call (the tests) but Enter did nothing (heard 2026-11-30).
            if row.activate == nil and not binding.passive then row.activate = true end
            if used[row.key] then local n = 2; while used[row.key .. "/" .. n] do n = n + 1 end; row.key = row.key .. "/" .. n end
            used[row.key] = true
            binding.combat = true
            binding.model = binding.model or model
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            return row.key
        end
        local function command(name, arg) return { command = name, arg = arg } end

        -- The visible named controls, found by a walk on every whole read: a control is a game
        -- object, dead at the next tick, so none is kept (barMark). The host's refresh rule makes
        -- whole reads rare instead. A filtered bar has no mark and is read whole on every scan.
        local state = combat and combat.state and combat.state()
        local filterName = plain(read(model, "CurrentSingleHotbarFilter")) or ""
        local filtering = filterName ~= ""
        local named = {}
        if ui.walk then
            pcall(ui.walk, root, function(object)
                local name = tostring(read(object, "Name") or "")
                if NAMED[name] and not named[name] then named[name] = object end
            end, 6000, 80)
        end
        if not filtering then
            snapshot.mark = function(live) return barMark(read(live.object, "DataContext"), combat) end
        end
        local function enabled(name) return named[name] ~= nil and read(named[name], "IsEnabled") ~= false end
        -- Enter clicks the game's own button (HotBar.xaml): its Click triggers pick the command
        -- and turn the authored text into the parameter the command wants. Running a command
        -- from Lua with a string was refused or ignored (deck tabs said "unavailable", the class
        -- icon and the reactions line opened nothing, 2026-11-30).
        local function buttonIn(control)
            if not control then return nil end
            if tostring(control.Type or ""):find("Button", 1, true) then return control end
            local found
            if ui.walk then
                pcall(ui.walk, control, function(o)
                    if found then return true end
                    if o ~= control and tostring(o.Type or ""):find("Button", 1, true) then found = o; return true end
                end, 200, 12)
            end
            return found
        end
        local function clickBinding(control, fallback)
            local button = buttonIn(control)
            if button then return { click = button, tooltipControl = button } end
            -- The command fallback still shows the control's tooltip on Space.
            if fallback and control then fallback.tooltipControl = control end
            return fallback
        end
        -- Space: the tooltip the game hangs on this control (or on an element inside it,
        -- which H.tooltip searches for).
        local function withTip(binding, control)
            if control then binding.tooltipControl = control end
            return binding
        end
        -- An action's own card is the LSTooltip on its slot's contentContainer border
        -- (HotBar.xaml HotBarTemplate), bound to that slot. Found on Space only: the bar
        -- holds dozens of slots and the scan is not worth doing on every tick.
        local function slotTooltip(slot)
            return function()
                local found, want = nil, tostring(slot)
                if not ui.walk then return nil end
                pcall(ui.walk, root, function(o)
                    if found then return true end
                    if read(o, "Name") == "contentContainer" and tostring(read(o, "DataContext")) == want then
                        found = o; return true
                    end
                end, 8000, 96)
                return found
            end
        end
        -- A button's caption and shortcut from the game's input events (FindInputEventConverter).
        local events = {}
        for _, e in ipairs(list(uiData, "InputEvents")) do
            local id = read(e, "EventName") or read(e, "EventId") or read(e, "Id") or read(e, "Name")
            if id then events[enum(id) or tostring(id)] = e end
        end
        local function caption(id)
            local e = events[id]
            if not e then return nil end
            local c, key = plain(read(e, "Caption")), plain(read(e, "Shortcut"))
            if c and key then return c .. ", " .. key end
            return c
        end

        -- Character: portrait name and health, the class icon (character sheet), the level-up
        -- button while the game shows it (a level to take, out of combat), movement left.
        local actor = state and state.actor
        if actor then
            local line = actor.name
            if actor.health and actor.health.hp then line = line .. ", " .. actor.health.hp .. "/" .. tostring(actor.health.max) end
            add({ key = "character/portrait", label = line, stop = "character", role = "Text" }, { passive = true })
        end
        local sheetLabel = caption("ToggleInventory") or plain(QUICK_MENU.CharacterSheet)
        if named.ClassIcon and sheetLabel then
            add({ key = "character/sheet", label = sheetLabel, stop = "character" }, clickBinding(named.ClassIcon, command("CustomEvent", "ToggleCharacterPanel")))
        end
        local levelUpLabel = plain(TIP.HotBarLevelUpButton)
        if named.HotBarLevelUpButton and levelUpLabel then
            add({ key = "character/levelup", label = levelUpLabel, stop = "character", enabled = enabled("HotBarLevelUpButton") },
                clickBinding(named.HotBarLevelUpButton, command("StartLevelUp", character)))
        end
        local move = read(uiData, "MovementResourceCostPreview")
        local moveValue = tonumber(read(move, "Value") or read(read(move, "ActionResource"), "Value"))
        if moveValue then
            add({ key = "character/movement", label = F("CombatMovementLeft", "%s movement", F("CombatMetres", "%s m", string.format("%.1f", moveValue))),
                stop = "character", role = "Text" }, { passive = true })
        end

        -- Weapons: the equipped weapons (a click attacks with them) and the switches.
        local equipment = read(character, "Equipment")
        for _, w in ipairs({ { "MeleeWeapon", "MeleeMainHand", "UseMeleeWeaponCommand" }, { "RangedWeapon", "RangedMainHand", "UseRangedWeaponCommand" } }) do
            local vm = read(equipment, w[2])
            local item = vm and (read(vm, "Item") or vm)
            local name = item and plain(read(item, "Name"))
            if named[w[1]] and name then
                add({ key = "weapons/" .. w[1], label = name, stop = "weapons", enabled = enabled(w[1]) },
                    withTip(command(w[3]), named[w[1]]))
            end
        end
        local setLabel = caption("ToggleWeaponSet")
        if named.MeleeToggle and setLabel then
            add({ key = "weapons/set", label = setLabel, stop = "weapons", role = "TickBox", value = read(pcp, "HasRangedSetActive") == true,
                enabled = enabled("RangedToggle") or enabled("MeleeToggle") }, withTip(command("SwitchWeaponSetCommand"), named.MeleeToggle))
        end
        local dualLabel = caption("ToggleDualWielding")
        if named.DualWieldToggle and dualLabel and read(pcp, "IsDualWieldingAllowed") == true then
            add({ key = "weapons/dual", label = dualLabel, stop = "weapons", role = "TickBox",
                value = read(pcp, "IsDualWieldingToggledOn") == true, enabled = enabled("DualWieldToggle") },
                withTip(command("ToggleDualWieldingCommand"), named.DualWieldToggle))
        end
        if named.LightSourceToggle and plain(TIP.LightSourceToggle) then
            add({ key = "weapons/light", label = plain(TIP.LightSourceToggle), stop = "weapons",
                enabled = enabled("LightSourceToggle") }, withTip(command("SwapLightSourceCommand"), named.LightSourceToggle))
        end

        -- Actions: one zone per bar, in the order the bar draws them; Ctrl+Up/Down jumps.
        local function barTitle(kind) return barName(kind, character) end
        -- Only what the bar shows now (HotBar.xaml, heard 2026-11-30: a filter picked and every
        -- action still listed). The Passives and Custom decks and the resource filter's
        -- SingleHotBar are drawn over the bars; otherwise the Concertina gives the whole width
        -- to CurrentShownDeck (HYPOTHESIS: the side bar goes with Common), or shows all.
        local deckShown = enum(read(read(model, "CurrentShownDeck"), "HotBarType"))
        local filterText = plain(read(model, "CurrentSingleHotbarFilter"))
        local variants = read(model, "IsShowingAContainerWithVariants") == true and read(model, "SingleHotBar") ~= nil
        local bars, forced = list(pcp, "KeyboardHotBars"), nil
        if variants then
            -- The variants, untitled: the spell's name is in each of them.
            bars, forced = { read(model, "SingleHotBar") }, "SingleHotBar"
        elseif read(model, "IsShowingPassivesDeck") == true and read(pcp, "PassivesHotBar") then
            bars, forced = { read(pcp, "PassivesHotBar") }, "PassivesHotBar"
        elseif read(model, "IsShowingCustomDeck") == true and read(pcp, "CustomHotBar") then
            bars, forced = { read(pcp, "CustomHotBar") }, "CustomHotBar"
        elseif filterText and filterText ~= "" and read(model, "SingleHotBar") then
            bars, forced = { read(model, "SingleHotBar") }, "SingleHotBar"
            snapshot.regionTitles["zone/SingleHotBar"] = filterText
        elseif deckShown and deckShown ~= "InvalidHotBar" then
            local only = {}
            for _, bar in ipairs(bars) do
                local kind = enum(read(bar, "HotBarType"))
                if kind == deckShown or (deckShown == "CommonHotBar" and kind == "FixedSideBar") then only[#only + 1] = bar end
            end
            if #only > 0 then bars = only end
        end
        for b, bar in ipairs(bars) do
            local kind = forced or enum(read(bar, "HotBarType")) or tostring(b)
            local region = "zone/" .. (kind == "FixedSideBar" and "CommonHotBar" or kind)
            snapshot.regionTitles[region] = snapshot.regionTitles[region] or barTitle(kind)
            local any = false
            for s, slot in ipairs(list(bar, "SlotList")) do
                local content = read(slot, "Content")
                if content then
                    any = true
                    local item = enum(read(slot, "SlotType")) == "Item"
                    local label, usable = slotLabel(slot, content, item)
                    local id = tostring(read(content, "PrototypeID") or read(content, "EntityUUID") or (b .. "/" .. s))
                    local upcasts = (not item) and list(content, "SpellUpcast") or {}
                    local key = add({ key = "slot/" .. kind .. "/" .. id, label = label, stop = "actions", region = region,
                        activate = true, secondary = #upcasts > 1 or nil },
                        { slot = slot, usable = usable, findTooltip = slotTooltip(slot), description = description(content) })
                    snapshot.initialKey = snapshot.initialKey or key
                    if #upcasts > 1 and M.expanded[key] then
                        for _, upcast in ipairs(upcasts) do
                            local level = tonumber(read(upcast, "SlotLevel")) or 0
                            local can = read(upcast, "CanUse") == true
                            local text = F("CombatAtLevel", "at level %s", level)
                            if not can then text = T("CombatUnavailable", "unavailable") .. ", " .. text end
                            add({ key = key .. "/level/" .. level, label = text, stop = "actions", region = region, activate = true },
                                { slot = upcast, usable = can })
                        end
                    end
                end
            end
            if not any and kind == "CustomHotBar" and barTitle(kind) then
                -- The empty Custom bar is still on screen, to drop actions on.
                add({ key = "slot/CustomHotBar/empty", label = barTitle(kind), stop = "actions", region = region, role = "Text" },
                    { passive = true, bar = bar })
            end
        end
        -- The variants deck: the cursor lands on the first variant once the game shows them, and
        -- Escape is the deck's own close button (its click cancels and clears the deck), not the
        -- bar's close; back on the bar, the cursor lands on the spell again.
        if variants then
            local first
            for _, entry in ipairs(snapshot.entries) do
                if entry.stop == "actions" then first = entry.key break end
            end
            if M.landing and first then snapshot.landKey, M.landing = first, nil end
            if named.CloseFilterBtn then
                local close = clickBinding(named.CloseFilterBtn, command("ClearSingleHotbarCommand"))
                if close then
                    close.closesVariants, close.combat, close.model = true, true, model
                    bindings.closeVariants, snapshot.back = close, "closeVariants"
                end
            end
        elseif M.returning then
            for _, entry in ipairs(snapshot.entries) do
                if entry.key == M.returning then snapshot.landKey, M.returning = entry.key, nil break end
            end
        end

        -- Resources: what the turn has left; a click filters the bar to actions that use it, and
        -- a click on the filtering one shows every action again (the button's Click triggers).
        local resourceButtons = {}
        if named.ActionResourcesList and ui.walk then
            pcall(ui.walk, named.ActionResourcesList, function(o)
                if tostring(o.Type or ""):find("Button", 1, true) then
                    local dc = read(o, "DataContext")
                    if dc ~= nil then resourceButtons[tostring(dc)] = o end
                    return true
                end
            end, 600, 24)
        end
        for i, r in ipairs(list(uiData, "ActionResourcesCostPreview")) do
            local res = read(r, "ActionResource")
            local name = plain(read(res, "Name")) or plain(read(r, "Name"))
            -- The bar's own counter (HotBar.xaml) binds MaxValue on the ActionResource: the entry
            -- itself has none, and the row said "Channel Divinity, 1.0" (2026-12-09). The game
            -- keeps the counts as floats; whole ones are said without ".0".
            local function count(v) v = tonumber(v); return v and (v == math.floor(v) and string.format("%d", v) or tostring(v)) end
            local have = count(read(r, "Value") or read(res, "Value"))
            local max = count(read(r, "MaxValue") or read(res, "MaxValue"))
            -- Said in words, not "1/1": a German voice read that as a date and the full count went
            -- unheard, where "0/1" was said as numbers (2026-12-09).
            if name then
                local label = name
                if have and max then label = label .. ", " .. F("CombatResourceLeft", "%s of %s left", have, max)
                elseif have then label = label .. ", " .. F("CombatQuantity", "%s left", have) end
                if filterName == name then label = label .. ", " .. T("CombatFilterOn", "filter on") end
                add({ key = "resources/" .. i .. "/" .. name, label = label, stop = "resources" }, clickBinding(resourceButtons[tostring(r)], command("FilterActionResourceCommand", r)))
            end
        end
        -- The filtering row says so, as the game marks its button (HotBar.xaml: the bar's
        -- CurrentSingleHotbarFilter equals the resource's Name). The row under the cursor is said
        -- again when its words change, so Enter is heard as "filter on", and its absence when the
        -- filter is lifted; a bar opened with a filter still on says it on that row.
        local cantrips = plain(TIP.Cantrips)
        if named.CantripResourceButton and cantrips then
            local label = filterName == cantrips and (cantrips .. ", " .. T("CombatFilterOn", "filter on")) or cantrips
            add({ key = "resources/cantrips", label = label, stop = "resources" }, clickBinding(named.CantripResourceButton, command("FilterCantripsCommand", TIP.Cantrips)))
        end

        -- Reactions: each with its on/off state. They are switched on the character panel's
        -- reactions page (CharacterSheetTemplates_k InterruptPanelTemplate), which a click on
        -- the bar's reactions line opens; the row is that button, not a switch of its own.
        for i, interrupt in ipairs(list(pcp, "Interrupts")) do
            local name = plain(read(interrupt, "Name")) or plain(read(read(interrupt, "Interrupt"), "Name"))
            if name then
                add({ key = "reactions/" .. i .. "/" .. name, label = name, stop = "reactions",
                    value = read(interrupt, "Enabled") == true },
                    clickBinding(named.ReactionsLineBtn, command("CustomEvent", "ToggleInterrupts")))
            end
        end

        -- Sections: the tabs under the bar; a second click on the shown tab shows all again.
        -- Enter clicks the tab's own button (HotBar.xaml BottomLinks): its Click triggers pick
        -- the command and turn the authored text into the deck enum, and Passives runs
        -- SetIsShowingPassivesDeckCommand after its storyboard. Calling
        -- SetCurrentShownDeckCommand with a Lua string was refused: "unavailable" (2026-11-30).
        local shown = enum(read(read(model, "CurrentShownDeck"), "HotBarType"))
        local passives = read(model, "IsShowingPassivesDeck") == true
        local tabs = { { "HotbarDeckButton_Common", "CommonHotBar" }, { "HotbarDeckButton_Class", "ClassHotBar" },
            { "HotbarDeckButton_Items", "ItemHotBar" }, { "HotbarDeckButton_Passives", "PassivesHotBar" } }
        for _, tab in ipairs(tabs) do
            local title = barTitle(tab[2])
            if named[tab[1]] and title then
                local on = tab[2] == "PassivesHotBar" and passives or shown == tab[2]
                add({ key = "sections/" .. tab[2], label = title, stop = "sections", selected = on or nil },
                    clickBinding(named[tab[1]], command("SetCurrentShownDeckCommand", on and "InvalidHotBar" or tab[2])))
            end
        end
        if named.HotbarDeckButton_Custom and barTitle("CustomHotBar") then
            local custom = read(model, "IsShowingCustomDeck") == true
            add({ key = "sections/CustomHotBar", label = barTitle("CustomHotBar"), stop = "sections", selected = custom or nil },
                clickBinding(named.HotbarDeckButton_Custom, command("SetIsShowingCustomDeckCommand", not custom)))
        end

        -- Turn and rest.
        local turn = {
            { "EndTurnButton", caption("UIEndTurn"), "EndTurn" },
            { "CancelEndTurnButton", caption("UICancelEndTurn"), "CancelEndTurn" },
            { "FleeButton", caption("UIFleeFromCombat"), "Flee" },
            { "EnterFTBButton", caption("UIEnterTurnBased"), "ToggleTurnBasedMode" },
            { "ExitFTBButton", caption("UILeaveTurnBased"), "ToggleTurnBasedMode" },
            { "ShortRestItem", plain(TIP.ShortRestItem), "ShortRest" },
            { "LongRestItem", plain(TIP.LongRestItem), "CampTravel" },
            { "GoToCampItem", plain(TIP.GoToCampItem), "GoToCamp" } }
        for _, t in ipairs(turn) do
            if named[t[1]] and t[2] then
                local row = { key = "turn/" .. t[1], label = t[2], stop = "turn", enabled = enabled(t[1]) }
                if t[1] == "FleeButton" and not row.enabled then
                    local cause = plain(read(pcp, "FleeBlockCause"))
                    if cause then row.label = row.label .. ", " .. cause end
                end
                add(row, withTip(command(t[3]), named[t[1]]))
            end
        end

        -- Bar options.
        if named.LockHotbarButton and plain(TIP.LockHotbarButton) then
            add({ key = "options/lock", label = plain(TIP.LockHotbarButton), stop = "options", role = "TickBox",
                value = read(pcp, "HotBarUnlocked") ~= true }, withTip(command("LockHotBarCommand", model), named.LockHotbarButton))
        end
        for _, o in ipairs({ { "IncreaseHotbarRowsButton", "IncreaseRowsCommand" }, { "DecreaseHotbarRowsButton", "DecreaseRowsCommand" } }) do
            if named[o[1]] and plain(TIP[o[1]]) then
                add({ key = "options/" .. o[1], label = plain(TIP[o[1]]), stop = "options", enabled = enabled(o[1]) }, withTip(command(o[2]), named[o[1]]))
            end
        end

        -- Turn order.
        if state and state.inCombat and combat.order then
            for i, who in ipairs(combat.order()) do
                local bits = { who.name }
                if who.enemy then bits[#bits + 1] = T("CombatEnemy", "enemy") end
                if who.current then bits[#bits + 1] = T("CombatActingNow", "acting now") end
                if who.health and who.health.hp then
                    bits[#bits + 1] = who.health.hp <= 0 and T("CombatDown", "down")
                        or F("CombatHealth", "%s of %s health", who.health.hp, who.health.max)
                end
                add({ key = "order/" .. i .. "/" .. who.name, label = table.concat(bits, ", "), stop = "order", role = "Text" },
                    { passive = true })
            end
        end

        if #snapshot.entries == 0 then return nil, "action bar empty" end
        snapshot.initialKey = snapshot.initialKey or snapshot.entries[1].key
        bindings.close = { combat = true, close = true }
        return snapshot, bindings
    end

    function G.perform(binding, action, key)
        if action == "focus" then return true end
        if binding.close then
            if action ~= "activate" then return false end
            M.open = false
            ui.speak(T("CombatHudClosed", "Action bar closed"))
            return true
        end
        if binding.passive then return false end
        -- Escape on the variants deck: back on the bar, the cursor returns to the spell.
        if binding.closesVariants and action == "activate" then M.returning = M.variantsFrom end
        if action == "secondary" and key and binding.slot then
            M.expanded[key] = not M.expanded[key] or nil
            return true
        end
        if action ~= "activate" then return false end
        -- A section tab: the game's own button is clicked.
        if binding.click then
            if not ui.press then return false end
            local ok, done = pcall(ui.press, binding.click)
            return ok and done == true
        end
        -- A button runs the command its click runs (HotBar.xaml).
        if binding.command then
            local command = read(binding.model, binding.command)
            if not command then return false end
            return pcall(function() command:Execute(binding.arg) end)
        end
        if not binding.slot then return false end
        if not binding.usable then
            -- Enter on an unavailable action says why instead (its label already does).
            ui.speak(T("CombatUnavailable", "unavailable"))
            return true
        end
        local command = read(binding.model, "UseSlotCommand")
        if not command then return false end
        local ok = pcall(function() command:Execute(binding.slot) end)
        -- A spell with variants readies nothing: the game shows its variants on the bar, and the
        -- bar stays open on them (M.landing). Known by its own variants list alone (2026-12-09:
        -- Knowledge of the Ages lists 5, each variant none). The open deck is no sign: it is
        -- still open when a variant is pressed, and taking it for one kept the bar open on every
        -- variant and put the cursor back on the first instead of aiming.
        local content = ok and read(binding.slot, "Content")
        local variantCount = content and #list(content, "SpellVariants") or 0
        if ok and variantCount > 0 then
            if ui.trace then
                ui.trace(string.format("variants %s: %d listed", tostring(plain(read(content, "Name"))), variantCount))
            end
            M.landing, M.variantsFrom = key or true, key
            return true
        end
        -- Back to the world: aiming happens there (period, comma, I, Enter, Backspace).
        if ok then
            M.open = false
            -- The combat layer keeps what was chosen: out of a fight the main-hand attack was
            -- chosen and the game showed nothing readied (live 2026-11-30).
            local content = read(binding.slot, "Content")
            local combat = _G.WorldUI and _G.WorldUI.combat
            if content and combat and combat.chose then
                combat.chose(tostring(read(content, "PrototypeID") or ""), plain(read(content, "Name")), read(content, "SpellSlotLevel"))
            end
        end
        return ok
    end
    return G
end

return M
