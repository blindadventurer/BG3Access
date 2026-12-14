-- Keyboard character panel, inventory page, from the installed Game.pak (extracted 2026-11-20):
--   CharacterPanel.xaml  x:Name CharacterPanel, ContextName Alchemy, ls:DCAlchemy.
--     InventoryToggleButton, SpellbookToggleButton, AlchemyToggleButton, IllithidToggleButton
--                         the page tabs (LSRadioButton, CustomEvent Toggle*); the checked one is
--                         disabled by its style. The inventory, spellbook and alchemy pages are
--                         adapted; the illithid page offers its tabs and Close.
--     CharacterInfoPanel  the stats column left of the paperdoll on the inventory page
--                         (CharacterSheetTemplates_k CharSheetTabController): a TabControl of
--                         SummaryTab, SkillsTab and DetailsTab, only the selected one drawn. The
--                         layer offers it as a page of its own, "Character Sheet", after
--                         Inventory: the game keeps it beside the bag, and the player wanted the
--                         bag without the stats ahead of it (2026-12-13). Picking it changes what
--                         the layer reads, not the game's page.
--     NameStack, XPBar    the selected character's name and "Level N" (rendered).
--     CloseButton         CloseRequestCommand, BoundEvent UICancel.
--     InventoryLockToggle (DataTemplates_k InventoryLock) ToggleInventoryLockCommand.
--     PopoutFilters       PopOutInventoryTemplate: shown while Equipment.ShowAvailableEquipment.
--   CharacterSheetTemplates_k.xaml
--     CharacterEquipmentTemplate  one LSButton per slot, DataContext the slot VM (SlotType,
--                         Item, IsEnabled). Click: ShowAvailableEquipmentDelayedCommand(slot),
--                         which opens the available-equipment popup; double click:
--                         UnequipItemCommand(slot); its root Grid has a ContextMenuFillBehavior
--                         (Context Equipment).
--     CharacterInventoryTemplate  ListBox InventoryHolder over the filtered slots
--                         (VMInventorySlot: Index, Object = ls.VMItem). The item container style
--                         runs UseGameObject(Object) on double click and carries the item
--                         ContextMenuFillBehavior (Context Inventory). The panel is an LSGrid,
--                         not virtualized.
--     PopOutInventoryTemplate  ListBox PopOutInventoryHolder; each item is an LSButton running
--                         UseGameObject(Object) on a single click (equips it); the popup's
--                         SmallCloseButton runs HideAvailableEquipmentCommand.
--   CharacterSheetTemplates.xaml  WeightBarTemplate currentWeightText / maxWeightText;
--                         SelectedEquipmentSlotTextBlockStyle names the slots.
-- Backspace is the graph's right click: it raises ContextMenuOpening on the item's cell
-- (Ext.Graph.OpenContextMenu), as Noesis does on a right button up, and the open ContextMenu
-- becomes the screen until it closes. Its entries are MenuItems whose Header is a view model
-- (Header text, IsTitle, IsEnabled; ref/bg3 Game/ContextMenu.lua, verified there 2026-09-24).
--
-- Controller screens, followed: the game drives them, the graph presses nothing, takes no key
-- and says where the game's focus (the widget's FocusedElement) is. Read from the Patch 8
-- GUI pak (Game/Mods/MainUI/GUI/Pages and Public/Game/GUI/Library), 2026-12-02:
--   CharacterPanel_c.xaml  x:Name CharacterPanel_c, ContextName CharacterPanels, its body
--                         PreloadedCharacterPanel_c.xaml. Every party member's bag at once: an
--                         Expander SingleInventoryRoot per character (DataContext the character,
--                         header ExpanderButton with the name in Title), its ListBox
--                         PlayerInventory of ListBoxItems (DataContext the slot, Object the item;
--                         the focused cell is CellRoot, DataContext the item). The bumpers turn
--                         a carousel whose choice is TabContentPresenter.Tag (Inventory, Features,
--                         Reactions, Skills, Extras; their names are the carousel's handles).
--                         Equipment: ContentControl EquipmentButtonRoot per slot, DataContext the
--                         VMEquipmentSlot (the keyboard's SlotType names). A on a slot opens
--                         EquipmentSelector (while Equipment.ShowAvailableEquipment), cells
--                         SlotRoot with the item. UIFilter opens InventoryFilter (and the
--                         selector its EquipmentFilter): LSCheckBoxes, Tag Sort for the sort
--                         options. The prompts are the LSButtons in Hints, captioned by their Tag;
--                         CancelMultiSelectButton shows only while items are being picked.
--   ActiveSearch_c.xaml    x:Name ActiveSearch (controller only), held A in the world: the rows
--                         FocusableContent of InteractableObjectsList, one per
--                         CurrentPlayer.UIData.InteractableObjects entry (Name, Count,
--                         IsContainer, HasLoot, HasBeenOpened, HasIllegalInteraction).
--   SpellBook_c.xaml       x:Name SpellBook_c, no ContextName: the pad's spellbook, a screen of its
--                         own where the keyboard has a page of the character panel. Navigation is
--                         the ListBox of the character's books (the bumpers turn it), its Label the
--                         shown one's name (the class, Illithid Powers, Common Actions). In
--                         GeneralPanel each group is an Expander (ExpanderButtonTemplateSpellBook:
--                         the LSToggleButton ExpanderButton, its Title and the prepared count) over
--                         EntryRoot cells, DataContext the ls:VMCharacterAction: prepared spells,
--                         always prepared, then the cantrip, spell-level and action groups
--                         (ExpanderButtonFeatures, named for their level), metamagic and passives.
--                         InfoPanel's CastAbilityContainer, SpellDCContainer and SpellAttackContainer
--                         take the focus and show a value with no caption. PreparePanel, shown by
--                         X (UICreate), lays PreparedSpellsList over PreparableSpellGroups, whose
--                         cells mark a prepared spell by Activated. Prompts in ButtonHints and
--                         LearnSpellsButton, captioned by their Tag.
--
-- The context menu the pad opens on X is followed wherever it opens, read the way the Backspace
-- menu is: the open ls:ContextMenu of the focused element (or under it) on a followed screen, or
-- of WorldContextMenu.xaml's WorldContextEntity for a world object, which the host ranks above
-- everything while its popup is open. The game moves along the rows and presses them; the menu's
-- FocusElement (the legacy reader's measurement) is the row it is on. Which of the two carried a
-- menu is logged once per menu, until the game has been heard telling.
local M = {}
M.WIDGETS = { Alchemy = true }
M.NAME = "CharacterPanel"
-- A number ranks the screen above the one it opens over (the split box over a bag).
-- WorldContextMenu is followed only while its menu is open; the host ranks it then.
M.CONTROLLER = { CharacterPanel_c = true, ActiveSearch = true, SpellBook_c = true, Alchemy_c = true,
    WorldContextMenu = true }
-- Parts of the panel that hold nothing the graph reads, and no element the game's focus lands on:
-- their subtrees are never walked. The keyboard's info panel and paperdoll; on the pad the 3D
-- figure (PreloadedCharacterPanel_c.xaml PaperDollGrid; no focusable element in it, and none in
-- any log to 2026-12-07). The pad's stat column (Stats) stays: its level-up button, attack lines,
-- ratings and stat entries take the game's focus.
-- (The keyboard's stats column is read only as the layer's Character Sheet page, below.)
local UNREAD = { CharacterInfoPanel = true, CSPaperdoll = true, PaperDollGrid = true }
-- The followed screens that change only when the player acts (a11y-graph-host settledScreen):
-- while the pad is still, a scan there reads only the game's focus, not every bag again.
M.SETTLED = { CharacterPanel_c = true, SpellBook_c = true }

local PAGES = {
    { name = "InventoryToggleButton", handle = "h091222a8ga54fg4ac6g862dg4b260b2c37f0", panel = "CharacterSheetPage" },
    { name = "SpellbookToggleButton", handle = "h15329947gc691g4323gac0fge3fbcecb92d9", panel = "SpellBookPanel" },
    { name = "AlchemyToggleButton", handle = "h5fd98be2gf77dg4dedg9fbeg312c770c4aea", panel = "AlchemyPanel" },
    { name = "IllithidToggleButton", handle = "h2d773583g5f0dg4737g93d5g324f4bcfe2ac", panel = "IllithidPanel" },
}
local PAGE, PANEL = {}, {}
for i, page in ipairs(PAGES) do PAGE[page.name] = i; PANEL[page.panel] = i end
local SLOTS = {
    Helmet = "h58b71a66g5678g4147g937cg48c99e07c2d5", Breast = "h68f694c7g0fb3g4834gaac5gf97f2b38c8a7",
    Cloak = "h964f4414g7c0bg4715g831eg39bf21ce2745", MeleeMainHand = "h0e518959g37d5g4e35gbf7egc6afda67a039",
    MeleeOffHand = "h7cdae3b4g06abg4a48g8823ge88f2a4780f4", RangedMainHand = "hc329f807gcc38g44ecgb42eg48c2cb68decf",
    RangedOffHand = "hfa1f065fgade6g4c9bg994dgb9878543c145", Ring = "hc30ca60cgaa5cg40c5gad5dgd3f1d5857138",
    Underwear = "h0f579c48g7258g4366g96e7g01c5b072eacc", Boots = "h7391420agc641g4cc8gae1bgb575af1ddf56",
    Gloves = "h9f02bd2dg175fg4d2eg9c98gc24da803a7da", Amulet = "hcfa38834g8bc7g4cfbg9ceag7fcea042f28f",
    Ring2 = "h46199a04ga3a5g4e27g8d33g96a06b50041c", Wings = "h0aa05fd8gb25fg4ef7g8b8dga1aae9ff63dc",
    Horns = "ha8c9326bg7634g4eb0gb4d0gef8807e3f0a9", Overhead = "hd3cef5d2g4c6bg47f5g8b25g8500cb389599",
    MusicalInstrument = "hd29bbe68g0a7fg4861g8e94gf6e9ee63804d", VanityBody = "hfe9b6acfg7155g4caagaeecgb22782fb7b82",
    VanityBoots = "h86ab2cacgaccbg4c70g9ceag21a59ecab424",
    -- The light source slot's SlotType reads Max (verified 2026-11-20); the style names MAX Light Source.
    Max = "haedaccc7gffa0g4a2fg99bcg6703ffbb8ad7", LightSource = "haedaccc7gffa0g4a2fg99bcg6703ffbb8ad7",
}
-- The panel's reading order: left column top-down, right column, then the weapons. The
-- visual tree lists the right column first (DockPanel declaration order).
local SLOT_ORDER = {}
for i, slot in ipairs({ "Helmet", "Cloak", "Breast", "Gloves", "Boots", "Max", "LightSource", "VanityBody",
    "VanityBoots", "Underwear", "Amulet", "Ring", "Ring2", "MusicalInstrument", "MeleeMainHand", "MeleeOffHand",
    "RangedMainHand", "RangedOffHand" }) do SLOT_ORDER[slot] = i end
local INVENTORY = "h283ce3cbg6733g4d4fgb15ag88eaac9d99fa"
local EQUIPMENT = "h091222a8ga54fg4ac6g862dg4b260b2c37f0"
local PARTY_GOLD = "ha6564037g4678g44cdga274gadc09cbef56f"
local LOCK = "h1cc952dag4592g47e8gb4e7g2e3790f409e7"
local CLOSE = "h6fefa28bg2149g4cacga071gd95b236b2d0b"
local EMPTY = "h823595e6g550fg4614gb1ddgdcd323bb4c69"
-- The controller panel's carousel (DataTemplates_c.xaml FullScreenCarousel).
local TAB_NAMES = { Inventory = INVENTORY, Features = "hf47ecf7fg134ag450bgbd19g842767d4bf78",
    Reactions = "h2fda2a98g24aeg4745ga96fg486c04590c4e", Skills = "hbdc95889g6f3fg46efg9993g036cf077a0e7",
    Extras = "h55184fdbg4839g4f6fg95cdgc458fa9603d9" }
local FILTERS = "h8eb391adgf10dg4ff6g82e0gd51409b06d83"
local SORTING = "h9414328dgbabeg4602g82c1g4c947c1c8e34"
local SEARCH_TITLE = "hd3ed8394g34a6g4e76g9a43gcaf52ddb2dd4"
local STEAL = "h884b6c13g5338g497dga91bg582640938cf9"
-- Prompts held rather than tapped (ControllerDelayedHoldButtonStyle).
local HOLD = { ToggleInventoryLockButton = true, StartMultiSelectButton = true }
-- The rows the game's focus lands on in the character sheet's tabs (PreloadedCharacterPanel_c.xaml,
-- Patch 8 Hotfix 9, after the pad test of 2026-12-03 found them unlisted): the stat entries, each
-- condition, resistance, feature and skill, the experience bar, the level-up button and the
-- weapon lines. A group's header is its Expander's ExpanderButton.
-- The paperdoll's sections under their own headings (PreloadedCharacterPanel_c.xaml,
-- equipmentSlotLabelStyle): camp clothes, melee, ranged, light. The main section has none on
-- screen; it is the equipment itself. Camp shoes are named "Boots" by the game like the real
-- ones, so only the heading tells the two apart (heard 2026-12-03).
local EQUIPMENT_SECTIONS = { VanityArmorSlots = "hd0ce1dceg17fcg427cga007gad73bae7e0ab",
    MeleeSection = "hde2dafecgf6f5g489ag9baeg23d0610570f5", RangedSection = "h52df2583g5fc1g4182g9511g36238e4e0c19",
    LightSourceSection = "h9e813583g1a66g47aeg9d3cg4bb5ee402f04", EquipmentSlotsMainSection = false }
local SHEET_ROWS = { EntryRoot = true, FocusableContent = true, ExperienceBarRoot = true, LevelUp = true,
    MeleeText = true, MeleeTextOffHand = true, RangedText = true, RangedTextOffHand = true }
-- The reactions page's "Ask" switch caption (InterruptPanelTemplate, CharacterSheetTemplates_k).
local REACTION_ASK = "h0b717014gd250g44ccg9653g68b111f2fefb"
-- A reaction's price, as its row draws it (Reactions_c.xaml InterruptItemTemplate): the caption
-- "Cost" and, with no costs, "Free". The costs themselves are icons only.
local REACTION_COST, REACTION_FREE = "h8189a676g99feg436fgb9e6g7500c6690fb6", "ha37e3c9bg31f4g4ab3g8f70gd65ec2a913ce"
-- The pad spellbook's words: its name and the prepare overlay's title (SpellBook_c.xaml), and the
-- names of the three values under the portrait, which the page shows without a caption: its own
-- tooltip's (Spellcasting Ability) and the character sheet's (DataTemplates.xaml, IDString
-- SpellDifficultyCheck and SpellAttackBonus).
local SPELLBOOK = "h15329947gc691g4323gac0fge3fbcecb92d9"
local PREPARE_SPELLS = "h23ac2ed9g60c8g4d02gaedag5f37282cd1a5"
local SPELL_VALUES = { CastAbilityContainer = { "h3289692bg0388g4f68gad45g82b8fd0ffbf8", "Spellcasting Ability" },
    SpellDCContainer = { "h1eb444a8g4504g4584g8848g63dbed07edee", "Spell Save DC" },
    SpellAttackContainer = { "h78fc0f9agc230g4fb0g954egc7dc99ff702f", "Spell Attack" } }
local MENU_WAIT = 1000 -- ms a requested context menu may take to open
-- The Character Sheet page: its name (the quick menu's own caption), the stats column's tabs by
-- x:Name with their tooltips, and the section headings drawn inside the tabs (BaseTitleStyle and
-- the saving throws' title): conditions, resistances, features, approval, attributes, tags,
-- saving throws. A heading starts a stop of its own.
local CHARACTER_SHEET = "hf76cbcb4g83ddg49d3gb01cgd00359f84713"
local SHEET_TABS = { SummaryTab = "h890f4cddg2bdcg4bb2gb73eg43fe16b11b08", SkillsTab = "h12abe296ga0fbg44feg9451gb10a0bf92acb",
    DetailsTab = "he8e3236cgbf7eg4975gb5d8g3f4e3c0663f5" }
local SHEET_HEADINGS = { "h3baf1fe2g7d16g4d77gbc35gc17a90fb27d6", "h98a4ccfbg20f4g4294g9bf7g624c95711539",
    "h9f9bfc7dgf4cdg4198g83e3gcb974dd2e949", "hab8d8423g3797g4f2ega601g18f13af5add6", "h6f7a7018gd5f6g4c32g9386g6df0744d7ecd",
    "hd0bb8a34g4e48g4816g8ca0g234f3f99c934", "ha1262989ge5e8g47aegb0begd830dd1a946f" }
-- A resistance (ResistancesGridTemplate "Object") is drawn as icons only: its states.
local RESISTANCE_STATES = { Immune = { "SheetImmune", "immune" }, Resistant = { "SheetResistant", "resistant" },
    Vulnerable = { "SheetVulnerable", "vulnerable" } }
local SHEET_STATE_WAIT = 3000 -- ms without a read of the panel after which it was closed

function M.keyboard(widget, read)
    return M.WIDGETS[widget.name] == true and read(widget.object, "Name") == M.NAME
end

function M.new(host)
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local S = {}
    local menuRequest -- { key, deadline }: the entry whose context menu Backspace asked for
    -- How many menus were opened, so a menu opened again is a new one, whoever closed the last:
    -- a menu Backspace asked for, found open; the world's one menu, each time it is seen open
    -- after the host saw it closed (S.worldMenuClosed). Counting the menus the layer left kept
    -- one the game closed, and the next Shift+I opened on its old entry (2026-12-10).
    local menusOpened, worldMenuOpen = 0, false
    -- The Character Sheet page is the layer's, so the layer remembers it is on it: per panel,
    -- dropped when the panel was not read for a while (closed), so the panel opens on the bag.
    local sheetView, sheetRoot, sheetSeen = false, nil, 0
    local function id(object) return tostring(object) end
    local function now() return host.time and host.time() or 0 end
    local function enum(value)
        if value == nil then return nil end
        return tostring(value):match("([%w_]+)$")
    end
    local function number(value)
        value = tonumber(value)
        if not value then return nil end
        if value == math.floor(value) then return string.format("%d", value) end
        return string.format("%.1f", value)
    end
    local function find(root, test, cap)
        local found
        -- A row past the scan cap is simply not found.
        pcall(walk, root, function(object)
            if found then return true end
            if test(object) then found = object; return true end
        end, cap or 400, 32)
        return found
    end
    local function itemName(item)
        return item and text(read(item, "Name")) or host.translate("Item", "item")
    end
    local function itemLabel(item)
        local name = itemName(item)
        local count = tonumber(read(item, "Count")) or 1
        return count > 1 and host.format("LootItemCount", "%s, quantity %s", name, count) or name
    end
    local function itemStates(item)
        local states = {}
        if read(item, "IsNew") == true then states[#states + 1] = host.translate("InventoryNew", "new") end
        if read(item, "IsStolen") == true then states[#states + 1] = host.translate("Stolen", "stolen") end
        return #states > 0 and table.concat(states, ", ") or nil
    end
    local function itemDetails(item)
        local details = {}
        local description = text(read(item, "Description"))
        if description and not description:find("%[%d+%]") then details[#details + 1] = description end
        local gold = number(read(item, "Gold"))
        if gold then details[#details + 1] = host.format("LootValue", "Value in gold: %s", gold) end
        local stats = read(item, "Stats")
        local weight = stats and read(stats, "Weight")
        weight = weight and number(read(weight, "Value"))
        if weight then details[#details + 1] = host.format("LootWeight", "Weight: %s kg", weight) end
        return #details > 0 and table.concat(details, ". ") or nil
    end
    -- On the pad every bag is read again on each scan; an item's description, value and weight
    -- are read only when asked for (2026-12-07: a scan of the bags took 16 ms).
    local function detailsOnDemand(item) return function() return itemDetails(item) end end
    -- The element carrying an open ContextMenu inside owner (the owner included).
    local function openMenu(owner)
        local menu
        find(owner, function(object)
            local candidate = read(object, "ContextMenu")
            if candidate and read(candidate, "IsOpen") == true then menu = candidate; return true end
        end, 600)
        return menu
    end
    local function tooltipFinder(owner)
        return function() return find(owner, function(object) return read(object, "ToolTip") ~= nil end, 600) end
    end

    -- The rows of an open context menu: a title per IsTitle entry, then its entries.
    local function menuRows(menu)
        local items, rows = {}, {}
        walk(menu, function(object)
            if class(object):find("MenuItem", 1, true) then items[#items + 1] = object; return true end
        end, 4000, 48)
        local seen, section = {}, nil
        for i, item in ipairs(items) do
            local header = read(item, "Header")
            local label = header and text(read(header, "Header")) or host.label(item)
            if label and not seen[label] then
                seen[label] = true
                local heading = header and read(header, "IsTitle") == true
                -- An indented entry belongs to the title above it ("Give to" > a companion).
                if heading then section = label
                elseif section and header and read(header, "IsIndented") == true then
                    label = host.format("InventoryMenuSubItem", "%s: %s", section, label)
                else section = nil end
                local enabled = read(item, "IsEnabled") ~= false and not (header and read(header, "IsEnabled") == false)
                rows[#rows + 1] = { index = i, item = item, label = label, heading = heading, enabled = enabled }
            end
        end
        return rows
    end
    -- The open context menu as its own screen: a title per IsTitle entry, the entries, Close.
    local function menuSnapshot(widget, menu, title, ownerKey)
        -- Every menu is new: it opens on its first entry, not where the last menu was left. The
        -- game keeps one menu element for the world's objects, so its id and owner alone named
        -- each Shift+I menu the same, and it opened on the entry the last one was left on,
        -- mostly Close (2026-12-10, four of seven); the count of menus opened tells them apart.
        local snapshot = { key = "InventoryMenu", title = title, entries = {}, stopTitles = {}, resetFocus = true,
            context = widget.name .. ":menu:" .. id(menu) .. ":" .. tostring(ownerKey) .. ":" .. menusOpened }
        local bindings = {}
        for _, row in ipairs(menuRows(menu)) do
            local item, label, heading, enabled = row.item, row.label, row.heading, row.enabled
            local key = "menu/" .. row.index
            snapshot.entries[#snapshot.entries + 1] = { key = key, label = label, stop = "menu",
                role = heading and "Text" or "Button", speechRole = false, enabled = heading or enabled,
                activate = not heading }
            bindings[key] = heading and { inventory = true, passive = true, control = item }
                or { inventory = true, menuItem = item, enabled = enabled }
            snapshot.initialKey = snapshot.initialKey or (not heading and enabled and key) or nil
        end
        if #snapshot.entries == 0 then return nil end
        snapshot.entries[#snapshot.entries + 1] = { key = "menu/close", label = text(CLOSE) or "Close",
            stop = "menu", role = "Button", speechRole = false, enabled = true, activate = true }
        bindings["menu/close"] = { inventory = true, menuClose = menu }
        snapshot.back = "menu/close"
        snapshot.initialKey = snapshot.initialKey or snapshot.entries[1].key
        return snapshot, bindings
    end

    local function list(object, name)
        local collection = object and read(object, name)
        local out = {}
        if not collection then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" or count > 64 then return out end
        for i = 1, count do
            local value = collection[i]
            if value ~= nil then out[#out + 1] = value end
        end
        return out
    end
    -- A reaction's price in words (ls:VMInterrupt Costs, ls:VMActionResource each): the
    -- controller row draws each cost as an icon, its count when over one and a spell slot's
    -- level, so it was heard as "Cost:, 1 of 13" (issue #45, 2026-12-13).
    local function reactionCost(dc)
        if read(dc, "Costs") == nil then return nil end
        local parts, costs = {}, list(dc, "Costs")
        for _, cost in ipairs(costs) do
            if read(cost, "IsHidden") ~= true then
                local name = text(read(cost, "Name"))
                if name then
                    local count, level = tonumber(read(cost, "MaxValue")), tonumber(read(cost, "Level"))
                    if level and level > 0 then
                        name = host.format("ReactionCostLevel", "%s, level %s", name, number(level))
                    end
                    if count and count > 1 then
                        name = host.format("ReactionCostCount", "%s: %s", name, number(count))
                    end
                    parts[#parts + 1] = name
                end
            end
        end
        local caption = text(REACTION_COST) or "Cost"
        if #parts == 0 and #costs > 0 then return nil end
        if #parts == 0 then return host.format("ReactionCostLine", "%s: %s", caption, text(REACTION_FREE) or "Free") end
        return host.format("ReactionCostLine", "%s: %s", caption, table.concat(parts, ", "))
    end
    -- Its switches as the row's icons show them: on or off, then ask first or automatic; a
    -- reaction that cannot be used now says so.
    local function reactionState(dc)
        local parts = {}
        if read(dc, "Enabled") == false then parts[1] = host.translate("Off", "off")
        else
            parts[1] = host.translate("On", "on")
            parts[2] = read(dc, "Ask") == true and host.translate("ReactionAsk", "ask first")
                or host.translate("ReactionAutomatic", "automatic")
        end
        if read(dc, "CanUse") == false then parts[#parts + 1] = host.translate("Unavailableba691ba0", "unavailable") end
        return table.concat(parts, ", ")
    end

    -- Controller screens. The rendered text of a subtree, in order, each piece once.
    local function words(object, cap)
        local out, seen = {}, {}
        pcall(walk, object, function(child)
            local word = host.renderedText(child)
            if word and not seen[word] then seen[word] = true; out[#out + 1] = word end
            if word then return true end -- the complete TextBlock includes its Runs
        end, cap or 400, 32)
        return out
    end
    local function caption(object)
        local own = text(read(object, "Tag"))
        if own then return own end
        local found = words(object, 120)
        return #found > 0 and table.concat(found, ", ") or nil
    end
    -- A visible prompt: a button with a BoundEvent and a caption. The pad presses it, never the graph.
    local function prompt(object, name)
        local event = read(object, "BoundEvent")
        if not event or not class(object):find("Button", 1, true) then return nil end
        local label = caption(object)
        if not label then return nil end
        return { object = object, label = label, value = host.promptValue(object, HOLD[name]), name = name }
    end
    local function followSnapshot(key, title, context)
        local snapshot = { key = key, title = title, entries = {}, stopTitles = {}, regionTitles = {}, context = context }
        local bindings, used = {}, {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = row.speechRole or false
            if row.enabled == nil then row.enabled = true end
            if used[row.key] then
                local n = 2
                while used[row.key .. "/" .. n] do n = n + 1 end
                row.key = row.key .. "/" .. n
            end
            used[row.key] = true
            binding.inventory, binding.passive = true, true
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            return row.key
        end
        local function addPrompts(prompts)
            snapshot.stopTitles.actions = host.translate("LootActions", "Actions")
            for i, row in ipairs(prompts) do
                add({ key = "button/" .. tostring(row.name or i), label = row.label, value = row.value, stop = "actions" },
                    { control = row.object })
            end
        end
        return snapshot, bindings, add, addPrompts
    end
    local function cellRow(cell, item, multi)
        local selected = multi and read(cell, "IsSelected") == true or nil
        if item then
            return { label = itemLabel(item), reason = itemStates(item), selected = selected },
                { container = cell, model = item, description = detailsOnDemand(item), findTooltip = tooltipFinder(cell) }
        end
        return { label = text(EMPTY) or "Empty", role = "Text", selected = selected }, { container = cell }
    end

    local nameGapNoted
    -- CharacterPanel_c: the bags, the equipment, the selector, the filter drawer and the sheet's tabs.
    local function panel(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        if not character then return nil, "character panel model unavailable" end
        local owner, parties, slots, rows, prompts, groups, sections = {}, {}, {}, {}, {}, {}, {}
        local selector, filter, tab, hints, multi
        walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), class(object)
            if UNREAD[name] then return true end
            local area = parent and owner[id(parent)]
            if area then owner[id(object)] = area end
            local group = parent and groups[id(parent)]
            if group then groups[id(object)] = group end
            local section = parent and sections[id(parent)]
            if EQUIPMENT_SECTIONS[name] ~= nil then section = name end
            if section then sections[id(object)] = section end
            if name == "TabContentPresenter" then tab = read(object, "Tag") end
            if name == "InventoryFilter" or name == "EquipmentFilter" then
                filter = { root = object, boxes = {} }; owner[id(object)] = filter; return
            end
            if area and area.boxes then
                if kind:find("CheckBox", 1, true) then area.boxes[#area.boxes + 1] = object; return true end
                return
            end
            if name == "EquipmentSelector" then selector = { root = object, cells = {} }; owner[id(object)] = selector; return end
            if area and area == selector then
                if name == "SlotRoot" then selector.cells[#selector.cells + 1] = object; return true end
                if not selector.title and kind:find("TextBlock", 1, true) then selector.title = host.renderedText(object) end
                return
            end
            if name == "SingleInventoryRoot" then
                local party = { expander = object, character = read(object, "DataContext"), cells = {} }
                parties[#parties + 1] = party; owner[id(object)] = party
                return
            end
            if area and area.expander then
                if name == "ExpanderButton" then
                    area.header = object
                    local title = find(object, function(child) return read(child, "Name") == "Title" end, 120)
                    area.title = title and host.renderedText(title)
                    return true
                end
                if kind:find("ListBoxItem", 1, true) then area.cells[#area.cells + 1] = object; return true end
                return
            end
            if name == "EquipmentButtonRoot" then slots[#slots + 1] = { object = object, section = section }; return true end
            if name == "Hints" then hints = {}; owner[id(object)] = hints; return end
            if area and area == hints then
                if name == "CancelMultiSelectButton" then multi = true end
                local row = prompt(object, name)
                if row then prompts[#prompts + 1] = row; return true end
                if kind:find("Button", 1, true) then return true end
                return
            end
            if kind == "Expander" or kind:match("%.Expander$") then groups[id(object)] = { expander = object }; return end
            if name == "ExpanderButton" and group then rows[#rows + 1] = { object = object, header = group }; return true end
            if SHEET_ROWS[name] then rows[#rows + 1] = { object = object, group = group }; return true end
        end, 30000, 128)
        tab = type(tab) == "string" and TAB_NAMES[tab] and tab or (#parties > 0 and "Inventory") or nil
        -- The model's Name reads nothing on some characters (2026-12-03: "Inventory, Inventory");
        -- the bag header renders it, so the selected character's own header names it then.
        local person = text(read(character, "Name"))
        for _, party in ipairs(parties) do
            if not person and party.title and id(party.character) == id(character) then person = party.title end
        end
        if not person and not nameGapNoted and host.recordGap then
            nameGapNoted = true
            host.recordGap("character name unread: CharacterPanel_c SelectedCharacter.Name", tostring(read(character, "Name")))
        end
        local context = table.concat({ widget.name, id(root), id(model), id(character), tostring(tab) }, ":")
        local equipment = read(character, "Equipment")

        -- The filter drawer sits over the page while it is open.
        if filter and #filter.boxes > 0 then
            local snapshot, bindings, add = followSnapshot("InventoryFilters", text(FILTERS) or "Filters",
                context .. ":filters:" .. id(filter.root))
            snapshot.stopTitles.filters, snapshot.stopTitles.sort = text(FILTERS), text(SORTING)
            for i, box in ipairs(filter.boxes) do
                local content = read(box, "Content")
                local label = text(content) or (content and type(content) ~= "string" and text(read(content, "Name")))
                if not label then
                    local found = words(box, 60)
                    label = #found > 0 and table.concat(found, ", ") or nil
                end
                if label then
                    local tag = tostring(read(box, "Tag") or "")
                    add({ key = "filter/" .. i, label = label, stop = (tag == "Sort" or tag == "EquipmentSort") and "sort" or "filters",
                        selected = read(box, "IsChecked") == true or nil, enabled = read(box, "IsEnabled") ~= false },
                        { control = box })
                end
            end
            if #snapshot.entries > 0 then return snapshot, bindings end
        end

        -- The equipment selector, opened by A on a slot.
        if selector and (not equipment or read(equipment, "ShowAvailableEquipment") ~= false) then
            local snapshot, bindings, add = followSnapshot("InventoryAvailable", selector.title or text(EQUIPMENT) or person
                or text(INVENTORY) or "Inventory",
                context .. ":available:" .. id(selector.root))
            snapshot.stopTitles.available = snapshot.title
            for i, cell in ipairs(selector.cells) do
                local item = read(cell, "DataContext")
                local row, binding = cellRow(cell, item)
                row.key, row.stop = item and "available/" .. tostring(read(item, "EntityUUID") or i) or "available/empty/" .. i, "available"
                binding.control, binding.container = cell, nil
                add(row, binding)
            end
            if #snapshot.entries == 0 then
                add({ key = "available/empty", label = text(EMPTY) or "Empty", stop = "available", role = "Text" }, { control = selector.root })
            end
            return snapshot, bindings
        end

        local tabName = tab and text(TAB_NAMES[tab]) or text(INVENTORY) or "Inventory"
        local snapshot, bindings, add, addPrompts = followSnapshot("Inventory",
            person and host.format("InventoryPanelTitle", "%s, %s", tabName, person) or tabName, context)
        snapshot.stopTitles.party, snapshot.stopTitles.equipment = text(INVENTORY), text(EQUIPMENT)
        snapshot.stopTitles.page = tabName
        if tab == "Inventory" then
            -- One zone per party member: the header names the bag the cursor has crossed into.
            for p, party in ipairs(parties) do
                local name = party.title or (party.character and text(read(party.character, "Name"))) or person
                    or text(INVENTORY) or "Inventory"
                local region = "party/" .. p
                snapshot.regionTitles[region] = name
                local header
                if party.header then
                    header = add({ key = region, label = name, stop = "party", region = region, expandable = true,
                        expanded = read(party.expander, "IsExpanded") ~= false }, { control = party.header })
                end
                for i, cell in ipairs(party.cells) do
                    local slot = read(cell, "DataContext")
                    local item = slot and read(slot, "Object")
                    local row, binding = cellRow(cell, item, multi)
                    row.key = item and "item/" .. p .. "/" .. tostring(read(item, "EntityUUID") or i) or "empty/" .. p .. "/" .. i
                    row.stop, row.region, row.parent = "party", region, header
                    add(row, binding)
                end
            end
        else
            for i, row in ipairs(rows) do
                local dc = read(row.object, "DataContext")
                local found = words(row.object, 120)
                -- A reaction (Reactions_c.xaml): its name, its switches and its price in words; A
                -- and X switch them, and the changed state is said on the row.
                local reaction = dc and type(read(dc, "Ask")) == "boolean" and type(read(dc, "Enabled")) == "boolean"
                    and text(read(dc, "Name"))
                if reaction then
                    local entry = { key = "row/" .. i, label = reaction, stop = "page", value = reactionState(dc),
                        reason = reactionCost(dc) }
                    if row.group and row.group.key then entry.parent = row.group.key end
                    add(entry, { control = row.object })
                elseif #found > 0 then
                    local entry = { key = "row/" .. i, label = table.concat(found, ", "), stop = "page" }
                    if row.header then
                        entry.expandable = true
                        entry.expanded = read(row.header.expander, "IsExpanded") ~= false
                        row.header.key = entry.key
                    elseif row.group and row.group.key then entry.parent = row.group.key end
                    add(entry, { control = row.object })
                end
            end
        end
        for _, placed in ipairs(slots) do
            local control = placed.object
            local region = placed.section and "section/" .. placed.section or nil
            if region then
                local heading = EQUIPMENT_SECTIONS[placed.section]
                snapshot.regionTitles[region] = heading and text(heading) or text(EQUIPMENT)
            end
            local slot = read(control, "DataContext")
            local slotType = slot and enum(read(slot, "SlotType"))
            if slotType then
                local item = read(slot, "Item")
                local slotName = text(SLOTS[slotType]) or slotType
                add({ key = "slot/" .. slotType, label = host.format("InventorySlotItem", "%s: %s", slotName,
                    item and itemLabel(item) or text(EMPTY) or "Empty"), stop = "equipment", region = region,
                    reason = item and itemStates(item) or nil },
                    { control = control, model = slot, description = item and detailsOnDemand(item) or nil,
                      findTooltip = tooltipFinder(control) })
            end
        end
        addPrompts(prompts)
        if #snapshot.entries == 0 then return nil, "character panel opening" end
        return snapshot, bindings
    end

    -- SpellBook_c: the shown book's groups and spells, the three values under the portrait and the
    -- prompts; while X has the prepare overlay up, the overlay alone, which covers the page.
    local function spellbook(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        if not character then return nil, "spellbook model unavailable" end
        local book, preparing, prompts, values = nil, false, {}, {}
        local rows, inOverlay, groups = { page = {}, overlay = {} }, {}, {}
        walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), class(object)
            if UNREAD[name] then return true end
            local up = parent and id(parent)
            if up and inOverlay[up] then inOverlay[id(object)] = true end
            local group = up and groups[up]
            if group then groups[id(object)] = group end
            -- The overlay is walked only while it is shown (the walk skips what is collapsed).
            if name == "PreparePanel" then preparing = true; inOverlay[id(object)] = true end
            local list = inOverlay[id(object)] and rows.overlay or rows.page
            if name == "Navigation" then
                local label = find(object, function(o) return read(o, "Name") == "Label" end, 120)
                book = label and host.renderedText(label)
                return true
            end
            if SPELL_VALUES[name] then values[#values + 1] = { object = object, name = SPELL_VALUES[name] }; return true end
            -- A group: the level groups (ExpanderButtonFeatures) name the level their spells share.
            if kind == "Expander" or kind:match("%.Expander$") then
                groups[id(object)] = { expander = object, levels = name == "ExpanderButtonFeatures" }
                return
            end
            -- Checked before the prompts: a focused header takes UIAccept as its BoundEvent.
            if name == "ExpanderButton" and group then list[#list + 1] = { object = object, header = group }; return true end
            if name == "EntryRoot" then list[#list + 1] = { object = object, group = group }; return true end
            local row = prompt(object, name)
            if row then prompts[#prompts + 1] = row; return true end
        end, 30000, 128)
        local person = text(read(character, "Name"))
        local named = text(SPELLBOOK) or "Spellbook"
        local title = preparing and (text(PREPARE_SPELLS) or "Prepare spells")
            or (book and host.format("InventoryPanelTitle", "%s, %s", named, book) or named)
        if person then title = host.format("InventoryPanelTitle", "%s, %s", title, person) end
        -- Another book (the bumpers) or the overlay is another screen, said with its title.
        local context = table.concat({ widget.name, id(root), id(model), id(character), tostring(book),
            preparing and "prepare" or "page" }, ":")
        local snapshot, bindings, add, addPrompts = followSnapshot(preparing and "SpellbookPrepare" or "Spellbook",
            title, context)
        snapshot.stopTitles.spells = host.translate("SpellbookSpells", "Spells")
        snapshot.stopTitles.prepared = host.translate("SpellbookPreparedList", "Prepared spells")
        for i, row in ipairs(preparing and rows.overlay or rows.page) do
            if row.header then
                local found = words(row.object, 120)
                if #found > 0 then
                    row.header.key = add({ key = "group/" .. i, label = table.concat(found, ", "), stop = "spells",
                        expandable = true, expanded = read(row.header.expander, "IsExpanded") ~= false },
                        { control = row.object })
                end
            else
                local action = read(row.object, "DataContext")
                local name = action and text(read(action, "Name"))
                if name then
                    local parts, level = { name }, tonumber(read(action, "SpellSlotLevel"))
                    if level and level > 0 and not (row.group and row.group.levels) then
                        parts[#parts + 1] = host.format("SpellbookLevel", "level %s", level)
                    end
                    -- Marked in the groups; the overlay's own list holds nothing else.
                    if preparing and row.group and read(action, "Activated") == true then
                        parts[#parts + 1] = host.translate("SpellbookPrepared", "prepared")
                    end
                    -- The overlay's own list of prepared spells stands in no group.
                    add({ key = "spell/" .. tostring(read(action, "PrototypeID") or name), label = table.concat(parts, ", "),
                        stop = (preparing and not row.group) and "prepared" or "spells",
                        parent = row.group and row.group.key or nil },
                        { control = row.object, model = action, findTooltip = tooltipFinder(row.object) })
                end
            end
        end
        if not preparing then
            for _, value in ipairs(values) do
                local found = words(value.object, 60)
                if #found > 0 then
                    add({ key = "value/" .. value.name[2], label = host.format("InventorySlotItem", "%s: %s",
                        text(value.name[1]) or value.name[2], table.concat(found, " ")), stop = "values" },
                        { control = value.object })
                end
            end
        end
        addPrompts(prompts)
        if #snapshot.entries == 0 then return nil, "spellbook opening" end
        return snapshot, bindings
    end

    -- Pieces of one drawn line said as one ("Salt:" "Thieves' Parasol" "0/1" -> "Salt: Thieves' Parasol, 0/1").
    local function joinParts(parts)
        local out = {}
        for _, part in ipairs(parts) do
            local last = out[#out]
            if last and last:match(":$") then out[#out] = last .. " " .. part
            elseif last and part:match("^%d+%s*/%s*%d+$") then out[#out] = last .. ", " .. part
            else out[#out + 1] = part end
        end
        return out
    end

    -- Alchemy_c (AlchemyPanel_c.xaml, Game.pak 2026-12-12): the pad's alchemy, a screen of its own.
    -- Navigation (the bumpers): SolutionsTab, ExtractsTab. Each group is an Expander RecipesExpander
    -- whose header is the LSToggleButton ExpanderButton (GroupName "(craftable/known)"), over
    -- EntryRoot rows, DataContext the recipe (Result.Item.NameAlchemy, CanBeCrafted, IsNew); the
    -- recipe the focus is on is SelectedRecipe, drawn in ExtractAndCrafting. ExtractAll on the
    -- extracts tab; IngredientsListBox when an ingredient is picked; Filters (UISort) the filter
    -- and sort switches; the prompts in Hints.
    local function alchemyPad(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local selected = model and read(model, "SelectedRecipe")
        local selectedId = selected and id(selected)
        local rows, prompts, groups, picks, switches = {}, {}, {}, {}, {}
        local tab, craft, extractAll
        walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), class(object)
            local up = parent and id(parent)
            local group = up and groups[up]
            if group then groups[id(object)] = group end
            if name == "Navigation" and kind:find("ListBox", 1, true) then
                local chosen = find(object, function(o)
                    return class(o):find("ListBoxItem", 1, true) ~= nil and read(o, "IsSelected") == true end, 60)
                tab = chosen and table.concat(words(chosen, 40), " ")
                return true
            end
            if name == "ExtractAndCrafting" then craft = object; return true end
            if name == "ExtractAll" then extractAll = object; return true end
            if name == "RecipesExpander" then groups[id(object)] = { expander = object }; return end
            if name == "ExpanderButton" and group then rows[#rows + 1] = { object = object, header = group }; return true end
            if name == "EntryRoot" and kind:find("ContentControl", 1, true) then
                rows[#rows + 1] = { object = object, group = group }
                return true
            end
            if name == "AvailableRecipesButton" or name == "SortByNameButton" or name == "SortByRecentlyAddedButton" then
                switches[#switches + 1] = object
                return true
            end
            if kind:find("ListBoxItem", 1, true) and name ~= "SolutionsTab" and name ~= "ExtractsTab" then
                picks[#picks + 1] = object
                return true
            end
            local row = prompt(object, name)
            if row then prompts[#prompts + 1] = row; return true end
        end, 30000, 128)
        local title = text(PAGES[3].handle) or "Alchemy"
        if tab and tab ~= "" then title = host.format("InventoryPanelTitle", "%s, %s", title, tab) end
        local context = table.concat({ widget.name, id(root), id(model), tostring(tab) }, ":")
        local snapshot, bindings, add, addPrompts = followSnapshot("Alchemy", title, context)
        snapshot.stopTitles.recipes = host.translate("AlchemyRecipes", "Recipes")
        snapshot.stopTitles.craft = host.translate("AlchemyCrafting", "Crafting")
        local crafting = craft and joinParts(words(craft, 600)) or {}
        if extractAll then
            local found = words(extractAll, 60)
            if #found > 0 then
                add({ key = "alchemy/extractAll", label = table.concat(found, " "), stop = "recipes" }, { control = extractAll })
            end
        end
        for i, row in ipairs(rows) do
            if row.header then
                local found = words(row.object, 60)
                if #found > 0 then
                    row.header.key = add({ key = "group/" .. i, label = table.concat(found, ""), stop = "recipes",
                        expandable = true, expanded = read(row.header.expander, "IsExpanded") == true },
                        { control = row.object })
                end
            else
                local dc = read(row.object, "DataContext")
                local found = words(row.object, 60)
                if #found > 0 then
                    local parts = { found[1] }
                    if dc and read(dc, "IsNew") == true then parts[#parts + 1] = host.translate("AlchemyNew", "new") end
                    if dc and read(dc, "CanBeCrafted") == false then
                        parts[#parts + 1] = host.translate("AlchemyMissing", "missing ingredients")
                    end
                    local chosen = selectedId ~= nil and dc ~= nil and id(dc) == selectedId
                    -- The recipe the focus is on is drawn on the right: said with it, so the player
                    -- hears what it takes without leaving the list.
                    add({ key = "recipe/" .. tostring(dc and id(dc) or i), label = table.concat(parts, ", "), stop = "recipes",
                        parent = row.group and row.group.key or nil,
                        reason = chosen and #crafting > 0 and table.concat(crafting, ". ") or nil },
                        { control = row.object, model = dc and read(dc, "Result") or nil })
                end
            end
        end
        for i, line in ipairs(crafting) do
            add({ key = "craft/" .. i, label = line, stop = "craft", role = "Text" }, { control = craft })
        end
        for i, cell in ipairs(picks) do
            local slot = read(cell, "DataContext")
            local item = slot and (read(slot, "Object") or read(slot, "Item") or slot)
            local found = words(cell, 60)
            local label = item and itemLabel(item) or table.concat(found, ", ")
            if label and label ~= "" then
                add({ key = "pick/" .. i, label = label, stop = "picks", selected = read(cell, "IsSelected") == true or nil },
                    { container = cell, model = item })
            end
        end
        for _, switch in ipairs(switches) do
            local found = words(switch, 60)
            if #found > 0 then
                local checked = read(switch, "IsChecked")
                add({ key = "switch/" .. tostring(read(switch, "Name")), label = table.concat(found, ", "), stop = "filters",
                    role = checked ~= nil and "TickBox" or "Button", speechRole = checked ~= nil, value = checked },
                    { control = switch })
            end
        end
        addPrompts(prompts)
        if #snapshot.entries == 0 then return nil, "alchemy opening" end
        return snapshot, bindings
    end

    -- ActiveSearch: what is in reach, in the game's order.
    local function search(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local rows, prompts = {}, {}
        walk(root, function(object)
            local name = read(object, "Name")
            if name == "FocusableContent" then rows[#rows + 1] = object; return true end
            local row = prompt(object, name)
            if row then prompts[#prompts + 1] = row; return true end
        end, 6000, 64)
        local snapshot, bindings, add, addPrompts = followSnapshot("ActiveSearch", text(SEARCH_TITLE) or "Search results",
            table.concat({ widget.name, id(root), id(model) }, ":"))
        for i, row in ipairs(rows) do
            local object = read(row, "DataContext")
            if object then
                local states = {}
                if read(object, "IsContainer") == true and read(object, "HasLoot") == false and read(object, "HasBeenOpened") == true then
                    states[#states + 1] = text(EMPTY) or "empty"
                end
                if read(object, "HasIllegalInteraction") == true then states[#states + 1] = text(STEAL) or "steal" end
                add({ key = "object/" .. tostring(read(object, "EntityUUID") or i), label = itemLabel(object), stop = "objects",
                    reason = #states > 0 and table.concat(states, ", ") or nil }, { control = row, model = object })
            end
        end
        if #snapshot.entries == 0 then
            add({ key = "objects/empty", label = text(EMPTY) or "Empty", stop = "objects", role = "Text" }, { control = root })
        end
        addPrompts(prompts)
        return snapshot, bindings
    end

    -- A context menu the game opened and drives (the pad's X): on the widget's focused element
    -- or under it, or the world's. Nil while none is open, and the screen is read as it is.
    local loggedMenu
    -- The open menu of WorldContextMenu.xaml's WorldContextEntity, the world object's menu.
    local function worldMenu(root)
        local entity = find(root, function(object) return read(object, "Name") == "WorldContextEntity" end, 200)
        local menu = entity and read(entity, "ContextMenu")
        if menu and read(menu, "IsOpen") == true then return menu end
    end
    function S.worldMenuClosed() worldMenuOpen = false end
    function S.followMenu(widget)
        local root, menu, source = widget.object, nil, nil
        if read(root, "Name") == "WorldContextMenu" then
            menu = worldMenu(root)
            source = "WorldContextEntity"
        else
            local focused = read(root, "FocusedElement")
            menu = focused and openMenu(focused)
            source = "FocusedElement"
        end
        if not menu then return nil end
        local rows = menuRows(menu)
        if #rows == 0 then return nil, "context menu opening" end
        local focus = read(menu, "FocusElement")
        local choices = 0
        for _, row in ipairs(rows) do if not row.heading then choices = choices + 1 end end
        local snapshot = { key = "ContextMenu", entries = {}, stopTitles = {}, modal = true,
            title = host.format("ContextMenuOpen", "Actions, %s", choices),
            context = widget.name .. ":followMenu:" .. id(menu) }
        local bindings = {}
        for _, row in ipairs(rows) do
            local key = "menu/" .. row.index
            snapshot.entries[#snapshot.entries + 1] = { key = key, label = row.label, stop = "menu",
                role = row.heading and "Text" or "Button", speechRole = false, enabled = row.heading or row.enabled }
            bindings[key] = { inventory = true, passive = true, control = row.item }
            if (focus and id(focus) == id(row.item)) or (not snapshot.focusKey and not focus
                and (read(row.item, "IsHighlighted") == true or read(row.item, "IsKeyboardFocused") == true)) then
                snapshot.focusKey, snapshot.focusSource = key, source .. (focus and "/FocusElement" or "/IsHighlighted")
            end
        end
        -- Choosing and closing are the game's: A on the row, B to close.
        for _, prompt in ipairs({ { "hd0c08193ga7f2g4a7eg8225g63748c7b3096", "Select", "UIAccept" },
            { CLOSE, "Close", "UICancel" } }) do
            local key = "button/" .. prompt[3]
            snapshot.entries[#snapshot.entries + 1] = { key = key, label = text(prompt[1]) or prompt[2], stop = "actions",
                role = "Button", speechRole = false, enabled = true, value = host.buttonName(prompt[3]) }
            bindings[key] = { inventory = true, passive = true, control = menu }
        end
        snapshot.stopTitles.actions = host.translate("LootActions", "Actions")
        if loggedMenu ~= id(menu) then
            loggedMenu = id(menu)
            host.log("context menu open on " .. source .. " of " .. tostring(widget.name) .. ": rows=" .. #rows
                .. " focus=" .. tostring(snapshot.focusKey))
        end
        return snapshot, bindings
    end

    -- The Character Sheet page: the stats column's tabs, then what the selected tab draws. The
    -- rows are what a sighted player reads by hovering: each element with a tooltip is one row of
    -- its words (Space opens that tooltip), and a line outside any is a line of text. Marks the
    -- sheet draws only as icons are said from the row's model: proficiency and expertise
    -- (VMSkill), saving throw proficiency and the primary ability (VMAbility), a resistance's
    -- damage type and state.
    -- The level is drawn under the paperdoll (XPBar), not in the column; it opens the Summary,
    -- which is where a player looks for it, not a stop of its own (heard 2026-12-13).
    local function sheetRows(sheet, add, snapshot, level, levelControl)
        local headings = {}
        for _, handle in ipairs(SHEET_HEADINGS) do
            local heading = text(handle)
            if heading then headings[heading] = true end
        end
        local tabs, rows, stop, sections = {}, {}, "sheet", 0
        local function flags(dc, parts)
            if not dc then return end
            if read(dc, "IsExpert") == true then parts[#parts + 1] = host.translate("SheetExpertise", "expertise")
            elseif read(dc, "IsProficient") == true then parts[#parts + 1] = host.translate("SheetProficient", "proficient") end
            if read(dc, "HasSavingThrowProficiency") == true then
                parts[#parts + 1] = host.translate("SheetSavingThrowProficient", "proficient in saving throws")
            end
            if read(dc, "IsPrimary") == true then parts[#parts + 1] = host.translate("SheetPrimaryAbility", "primary ability") end
        end
        local function resistance(dc, parts)
            local kind = enum(read(dc, "DamageType"))
            if not kind then return end
            local names = _G.Pad and _G.Pad.DAMAGE_LABELS
            parts[#parts + 1] = (names and names[kind]) or kind
            local said = {}
            for _, field in ipairs({ "Full", "NonMagical", "Magical" }) do
                local state = RESISTANCE_STATES[enum(read(dc, field)) or ""]
                if state and not said[state[1]] then
                    said[state[1]] = true
                    parts[#parts + 1] = host.translate(state[1], state[2])
                end
            end
        end
        walk(sheet, function(object)
            local name, kind = read(object, "Name"), class(object)
            if kind:find("TabItem", 1, true) then
                local handle = SHEET_TABS[name]
                if handle then tabs[#tabs + 1] = { object = object, name = name, label = text(handle) or name } end
                return true
            end
            if read(object, "ToolTip") ~= nil then
                local dc = read(object, "DataContext")
                local parts = name == "Object" and {} or words(object)
                if name == "Object" then resistance(dc, parts) end
                if #parts == 0 then return true end
                flags(dc, parts)
                rows[#rows + 1] = { object = object, label = table.concat(parts, ", "), stop = stop, tip = true }
                return true
            end
            if kind:find("TextBlock", 1, true) then
                local line = host.renderedText(object)
                if line and headings[line] then
                    sections = sections + 1
                    stop = "sheet/" .. sections
                    snapshot.stopTitles[stop] = line
                elseif line and line ~= "" and not line:match("^[%s%p]+$") then
                    rows[#rows + 1] = { object = object, label = line, stop = stop }
                end
                return true
            end
        end, 20000, 96)
        local current, currentName
        for _, tab in ipairs(tabs) do
            local selected = read(tab.object, "IsSelected") == true
            if selected then current, currentName = tab.label, tab.name end
            add({ key = "sheettab/" .. tab.name, label = tab.label, stop = "sheettabs", selected = selected or nil,
                activate = not selected }, { select = tab.object })
        end
        snapshot.stopTitles.sheet = current
        if level and currentName == "SummaryTab" then table.insert(rows, 1, { object = levelControl, label = level, stop = "sheet" }) end
        for i, row in ipairs(rows) do
            local key = add({ key = "sheet/" .. i, label = row.label, stop = row.stop, role = "Text" },
                { passive = true, control = row.object, tooltipControl = row.tip and row.object or nil })
            snapshot.initialKey = snapshot.initialKey or key
        end
        if #rows == 0 then
            add({ key = "sheet/empty", label = text(EMPTY) or "Empty", stop = "sheet", role = "Text" },
                { passive = true, control = sheet })
        end
    end

    function S.inspect(widget)
        -- The world object's menu reaches here on the keyboard (the host follows it only on the
        -- pad): the game gives that menu no keys (heard 2026-12-04, Shift+I: said, and the
        -- arrows did nothing), so the graph drives it as it drives Backspace's menu.
        if read(widget.object, "Name") == "WorldContextMenu" then
            local menu = worldMenu(widget.object)
            if not menu then worldMenuOpen = false; return nil, "world context menu closed" end
            if not worldMenuOpen then worldMenuOpen, menusOpened = true, menusOpened + 1 end
            local choices = 0
            for _, row in ipairs(menuRows(menu)) do if not row.heading then choices = choices + 1 end end
            local snapshot, bindings = menuSnapshot(widget, menu, host.format("ContextMenuOpen", "Actions, %s", choices), "world")
            if snapshot then return snapshot, bindings end
            return nil, "context menu opening"
        end
        local screen = M.CONTROLLER[tostring(read(widget.object, "Name") or "")]
        if screen then
            local name = read(widget.object, "Name")
            if name == "ActiveSearch" then return search(widget) end
            if name == "SpellBook_c" then return spellbook(widget) end
            if name == "Alchemy_c" then return alchemyPad(widget) end
            return panel(widget)
        end
        local root = widget.object
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local character = player and read(player, "SelectedCharacter")
        if not character then return nil, "character panel model unavailable" end

        local tabs, page, buttons, texts = {}, nil, {}, {}
        local inventory, popup = { containers = {} }, { containers = {} }
        local slots = {}
        local spellbook, alchemy, sheet
        local owner = {} -- id(object) -> "inventory" / "popup" / "xp"
        walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), class(object)
            local area = parent and owner[id(parent)]
            if area then owner[id(object)] = area end
            if PANEL[name] then
                page = page or PANEL[name]
                if name == "SpellBookPanel" then spellbook = object end
                if name == "AlchemyPanel" then alchemy = object end
                if name ~= "CharacterSheetPage" then return true end
            end
            if name == "CharacterInfoPanel" then sheet = object; return true end
            if UNREAD[name] then return true end
            if PAGE[name] then tabs[PAGE[name]] = object; return true end
            if name == "CloseButton" or name == "InventoryLockToggle" then buttons[name] = object; return true end
            if name == "NameStack" or name == "currentWeightText" or name == "maxWeightText" then
                texts[name] = host.label(object); return true
            end
            if name == "XPBar" then owner[id(object)] = "xp"; return end
            if area == "xp" then
                if not texts.level and kind:find("TextBlock", 1, true) then texts.level = host.renderedText(object) end
                return true
            end
            if name == "InventoryHolder" then inventory.list = object; owner[id(object)] = "inventory"; return end
            if name == "EquipmentInvHolder" then popup.root = object; owner[id(object)] = "popup"; return end
            if area == "popup" then
                if name == "PopOutInventoryHolder" then popup.list = object; return end
                if name == "EquipmentFilterHeader" then popup.title = host.renderedText(object); return true end
            end
            if (area == "inventory" or area == "popup") and kind:find("ListBoxItem", 1, true) then
                local slot = read(object, "DataContext")
                local target = area == "inventory" and inventory or popup
                if slot then target.containers[#target.containers + 1] = { container = object, slot = slot } end
                return true
            end
            if area == "popup" and not popup.close and kind:find("Button", 1, true) then popup.close = object; return true end
            if kind:find("LSButton", 1, true) then
                local slot = read(object, "DataContext")
                if slot and read(slot, "SlotType") ~= nil then
                    slots[#slots + 1] = { button = object, slot = slot }
                    return true
                end
            end
        end, 20000, 96)

        local name = texts.NameStack or text(read(character, "Name")) or text(INVENTORY) or "Inventory"
        if sheetRoot ~= id(root) or now() - sheetSeen > SHEET_STATE_WAIT then sheetView = false end
        sheetRoot, sheetSeen = id(root), now()
        local onSheet = page == 1 and sheetView and sheet ~= nil
        local context = table.concat({ widget.name, id(root), id(model), id(character), tostring(page),
            onSheet and "sheet" or "" }, ":")

        -- A context menu Backspace asked for owns the screen while it is open.
        local entriesByKey = {}
        local function menuFor(key, ownerObject, title)
            if not menuRequest or menuRequest.key ~= key then return nil end
            local menu = openMenu(ownerObject)
            if menu then
                if not menuRequest.opened then menusOpened = menusOpened + 1 end
                menuRequest.opened = true
                return menuSnapshot(widget, menu, title, key)
            end
            if menuRequest.opened or now() > menuRequest.deadline then menuRequest = nil end
        end

        local snapshot = { key = "Inventory", title = name, entries = {}, context = context,
            stopTitles = { equipment = text(EQUIPMENT), items = text(INVENTORY), actions = nil } }
        local bindings, used = {}, {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = row.speechRole or false
            if row.enabled == nil then row.enabled = true end
            if used[row.key] then
                local n = 2
                while used[row.key .. "/" .. n] do n = n + 1 end
                row.key = row.key .. "/" .. n
            end
            used[row.key] = true
            binding.inventory = true
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            entriesByKey[row.key] = row
            return row.key
        end

        for i, tab in ipairs(PAGES) do
            local control = tabs[i]
            if control then
                local current = (page == i or read(control, "IsChecked") == true) and not (i == 1 and onSheet)
                -- Inventory and the layer's Character Sheet share the game's inventory page: on
                -- it, either one is only the layer's choice (sheet); elsewhere it is the game's tab.
                local binding = { control = control }
                if i == 1 then binding.sheet, binding.samePage = false, page == 1 end
                add({ key = "tab/" .. tab.name, label = text(tab.handle) or host.label(control) or tab.name,
                    stop = "tabs", selected = current or nil, activate = not current }, binding)
                if i == 1 then
                    add({ key = "tab/CharacterSheet", label = text(CHARACTER_SHEET) or "Character Sheet", stop = "tabs",
                        selected = onSheet or nil, activate = not onSheet },
                        { control = control, sheet = true, samePage = page == 1 })
                end
            end
        end

        -- The grid generates its cells a frame after the panel opens: wait, so the first item
        -- gets the initial focus (otherwise the screen opens on an equipment slot).
        if page == 1 and not onSheet and inventory.list and #inventory.containers == 0 and read(inventory.list, "HasItems") == true then
            return nil, "character panel opening"
        end
        if onSheet then
            sheetRows(sheet, add, snapshot, texts.level, root)
        elseif page == 1 then
            -- The available-equipment popup sits over the page; Escape closes it.
            if popup.root and (popup.list or popup.close) then
                local available = { key = "InventoryAvailable", title = popup.title or name, entries = {},
                    context = context .. ":available:" .. id(popup.root), stopTitles = {} }
                local availableBindings = {}
                for i, row in ipairs(popup.containers) do
                    local item = read(row.slot, "Object")
                    if item then
                        local button = find(row.container, function(object)
                            return class(object):find("Button", 1, true) ~= nil
                        end)
                        local key = "available/" .. tostring(read(item, "EntityUUID") or i)
                        local menu, menuBindings = menuFor(key, row.container, itemName(item))
                        if menu then return menu, menuBindings end
                        available.entries[#available.entries + 1] = { key = key, label = itemLabel(item),
                            stop = "available", role = "Button", speechRole = false, enabled = button ~= nil,
                            reason = itemStates(item), activate = true, secondary = true }
                        availableBindings[key] = { inventory = true, control = button, container = row.container,
                            list = popup.list, model = row.slot, description = itemDetails(item),
                            findTooltip = tooltipFinder(row.container) }
                        available.initialKey = available.initialKey or key
                    end
                end
                if #available.entries == 0 then
                    available.entries[1] = { key = "available/empty", label = text(EMPTY) or "Empty",
                        stop = "available", role = "Text", speechRole = false, enabled = true }
                    availableBindings["available/empty"] = { inventory = true, passive = true, control = popup.root }
                end
                if popup.close then
                    available.entries[#available.entries + 1] = { key = "available/close", label = text(CLOSE) or "Close",
                        stop = "available", role = "Button", speechRole = false, enabled = true, activate = true }
                    availableBindings["available/close"] = { inventory = true, control = popup.close }
                    available.back = "available/close"
                end
                available.initialKey = available.initialKey or available.entries[1].key
                return available, availableBindings
            end

            -- Summary: what the panel shows around the paperdoll.
            local summary = {}
            if texts.level then summary[#summary + 1] = texts.level end
            local gold = number(read(player, "PartyGold"))
            if gold then summary[#summary + 1] = host.format("InventoryGold", "%s: %s", text(PARTY_GOLD) or "Party Gold", gold) end
            if texts.currentWeightText and texts.maxWeightText then
                summary[#summary + 1] = host.format("InventoryWeight", "Weight: %s of %s",
                    texts.currentWeightText, texts.maxWeightText)
            end
            for i, line in ipairs(summary) do
                add({ key = "summary/" .. i, label = line, stop = "summary", role = "Text" },
                    { passive = true, control = root })
            end

            for _, row in ipairs(slots) do row.slotType = enum(read(row.slot, "SlotType")) or "?" end
            for i, row in ipairs(slots) do row.order = (SLOT_ORDER[row.slotType] or 100) * 1000 + i end
            table.sort(slots, function(a, b) return a.order < b.order end)
            for _, row in ipairs(slots) do
                local slotType = row.slotType
                local item = read(row.slot, "Item")
                local slotName = text(SLOTS[slotType]) or slotType
                local label = item and host.format("InventorySlotItem", "%s: %s", slotName, itemLabel(item))
                    or host.format("InventorySlotItem", "%s: %s", slotName, text(EMPTY) or "Empty")
                local key = "slot/" .. slotType
                local menu, menuBindings
                if item then menu, menuBindings = menuFor(key, row.button, itemName(item)) end
                if menu then return menu, menuBindings end
                add({ key = key, label = label, stop = "equipment", reason = item and itemStates(item) or nil,
                    enabled = read(row.button, "IsEnabled") ~= false and read(row.slot, "IsEnabled") ~= false,
                    activate = true, secondary = item ~= nil },
                    { control = row.button, slot = true, description = item and itemDetails(item) or nil,
                      findTooltip = item and tooltipFinder(row.button) or nil })
            end

            local items = 0
            for i, row in ipairs(inventory.containers) do
                local item = read(row.slot, "Object")
                if item then
                    items = items + 1
                    local key = "item/" .. tostring(read(item, "EntityUUID") or read(row.slot, "Index") or i)
                    local menu, menuBindings = menuFor(key, row.container, itemName(item))
                    if menu then return menu, menuBindings end
                    key = add({ key = key, label = itemLabel(item), stop = "items", reason = itemStates(item),
                        activate = true, secondary = true },
                        { item = item, owner = model, container = row.container, list = inventory.list,
                          model = row.slot, description = itemDetails(item),
                          findTooltip = tooltipFinder(row.container) })
                    snapshot.initialKey = snapshot.initialKey or key
                end
            end
            if items == 0 then
                add({ key = "items/empty", label = text(EMPTY) or "Empty", stop = "items", role = "Text" },
                    { passive = true, control = inventory.list or root })
            end
            if buttons.InventoryLockToggle then
                local lock = buttons.InventoryLockToggle
                add({ key = "button/lock", label = text(LOCK) or host.label(lock) or "Lock inventory", stop = "actions",
                    role = "TickBox", speechRole = true, value = read(lock, "IsChecked") == true, activate = true,
                    enabled = read(lock, "IsEnabled") ~= false }, { control = lock })
            end
        elseif page == 2 and spellbook then
            -- CharacterSheetTemplates_k MultiClassSpellbookTemplate (Game.pak 2026-11-28): each
            -- spell is an LSButton (Container in an action group, SlotButton in the prepared
            -- list) whose Command is ToggleCharacterAction(VMCharacterAction): prepare or
            -- unprepare, the click a sighted player makes. A prepared spell shows Checkmark.
            -- Headings and counters ("Prepared spells 4/6") are the panel's own text.
            local spells, groupStop, groups = 0, "spells", 0
            snapshot.stopTitles.spells = host.translate("SpellbookSpells", "Spells")
            snapshot.stopTitles.books = host.translate("SpellbookTabs", "Spellbooks")
            snapshot.stopTitles.reactions = host.translate("CombatHudReactions", "Reactions")
            local function lines(root)
                local out = {}
                pcall(walk, root, function(o)
                    if class(o):find("TextBlock", 1, true) then
                        local line = host.renderedText(o)
                        if line and line ~= "" and not line:match("^[%s%p]+$") then out[#out + 1] = line end
                        return true
                    end
                end, 200, 24)
                return out
            end
            walk(spellbook, function(object)
                local name, kind = read(object, "Name"), class(object)
                -- The books (CharacterSheetTemplates_k "Tabs", ls:VMSpellBook): each class, and the
                -- tadpole tab, which in keyboard mode is the reactions page. A click selects the
                -- row, so Enter selects it too.
                if name == "Tabs" and kind:find("ListBox", 1, true) then
                    walk(object, function(item)
                        if not class(item):find("ListBoxItem", 1, true) then return end
                        local dc = read(item, "DataContext")
                        local tadpole = dc ~= nil and tostring(read(dc, "SpellBookType")) == "TadPole"
                        local label = tadpole and host.translate("CombatHudReactions", "Reactions")
                            or table.concat(lines(item), ", ")
                        if label == "" then label = dc and text(read(dc, "Name")) or nil end
                        if label then
                            local selected = read(item, "IsSelected") == true
                            add({ key = "book/" .. tostring(dc and (read(dc, "SpellBookType") or read(dc, "Name")) or label)
                                .. "/" .. tostring(read(item, "TabIndex") or ""), label = label, stop = "books",
                                selected = selected or nil, activate = not selected, enabled = read(item, "IsEnabled") ~= false },
                                { select = item })
                        end
                        return true
                    end, 400, 24)
                    return true
                end
                -- A reaction's two switches (InterruptPanelTemplate): on or off
                -- (InterruptToggleDisableCommand, enabled while Available) and ask before use
                -- (InterruptChangeAskCommand). Their state is the view model's Enabled and Ask.
                if (name == "ToggleEnableButton" or name == "ToggleManagementButton") and kind:find("Button", 1, true) then
                    local dc = read(object, "DataContext")
                    local reaction = dc and text(read(dc, "Name"))
                    if not reaction then return true end
                    local ask = name == "ToggleManagementButton"
                    local value = dc and read(dc, ask and "Ask" or "Enabled")
                    if type(value) ~= "boolean" then value = read(object, "IsChecked") == true end
                    local label = ask and (reaction .. ", " .. (text(REACTION_ASK) or host.translate("ReactionAsk", "ask first")))
                        or reaction
                    add({ key = "reaction/" .. (ask and "ask/" or "on/") .. tostring(read(dc, "Id") or reaction), label = label,
                        stop = "reactions", role = "TickBox", speechRole = true, value = value, activate = true,
                        reason = not ask and reactionCost(dc) or nil,
                        enabled = read(object, "IsEnabled") ~= false }, { control = object })
                    return true
                end
                if name == "GroupName" and kind:find("TextBlock", 1, true) then
                    local title = host.renderedText(object)
                    if title then
                        groups = groups + 1
                        groupStop = "spells/" .. groups
                        snapshot.stopTitles[groupStop] = title
                    end
                    return true
                end
                if kind:find("Button", 1, true) then
                    local dc = read(object, "DataContext")
                    local spellName = dc and text(read(dc, "Name"))
                    if not spellName then return true end
                    local prepared = find(object, function(o) return read(o, "Name") == "Checkmark" end, 200) ~= nil
                    local inList = name == "SlotButton"
                    local level = tonumber(read(dc, "SpellSlotLevel"))
                    local parts = { spellName }
                    if level and level > 0 then parts[#parts + 1] = host.format("SpellbookLevel", "level %s", level) end
                    if inList then parts[#parts + 1] = host.translate("SpellbookRemove", "remove from prepared")
                    elseif prepared then parts[#parts + 1] = host.translate("SpellbookPrepared", "prepared") end
                    spells = spells + 1
                    local key = add({ key = "spell/" .. tostring(read(dc, "PrototypeID") or spellName) .. (inList and "/prepared" or ""),
                        label = table.concat(parts, ", "), stop = inList and "prepared" or groupStop,
                        activate = true, enabled = read(object, "IsEnabled") ~= false },
                        { control = object, findTooltip = tooltipFinder(object) })
                    snapshot.initialKey = snapshot.initialKey or key
                    return true
                end
                if kind:find("TextBlock", 1, true) and name ~= "SpellSlotLevel" then
                    local line = host.renderedText(object)
                    if line and not line:match("^[%s%p%d]+$") then
                        add({ key = "spellbook/text", label = line, stop = "spellbook", role = "Text" },
                            { passive = true, control = object })
                    end
                    return true
                end
            end, 20000, 96)
            snapshot.stopTitles.prepared = host.translate("SpellbookPreparedList", "Prepared spells")
            if spells == 0 then
                add({ key = "spellbook/empty", label = text(EMPTY) or "Empty", stop = "spellbook", role = "Text" },
                    { passive = true, control = spellbook })
            end
        elseif page == 3 and alchemy then
            -- CharacterSheetTemplates_k AlchemyPanelTemplate (Game.pak 2026-12-12), ls:DCAlchemy.
            -- Left: groups (PotionsList ... ExtractWaterList), each an ExpandToggle with its name
            -- and "(craftable/known)", its recipes listed while open; a recipe row is a Button
            -- running ChangeSelectedRecipe, the click that shows it on the right. Over them the
            -- filter AvailableRecipesButton and SortToggleButton. Right, once a recipe is chosen:
            -- its result, ingredients and the craft buttons, read as the panel draws them.
            snapshot.stopTitles.recipes = host.translate("AlchemyRecipes", "Recipes")
            snapshot.stopTitles.craft = host.translate("AlchemyCrafting", "Crafting")
            local selected = read(model, "SelectedRecipe")
            local selectedId = selected and id(selected)
            local function lines(root)
                local out = {}
                pcall(walk, root, function(o)
                    if class(o):find("TextBlock", 1, true) then
                        local line = host.renderedText(o)
                        if line and line ~= "" and not line:match("^[%s%p]+$") then out[#out + 1] = line end
                        return true
                    end
                end, 300, 24)
                return out
            end
            local group, groups, lastText = nil, 0, nil
            local function button(object, stop, fallback)
                local label = host.label(object) or table.concat(lines(object), ", ")
                if label == "" then label = fallback end
                if not label then return end
                local checked = read(object, "IsChecked")
                add({ key = "alchemy/" .. stop .. "/" .. tostring(read(object, "Name") or label), label = label, stop = stop,
                    role = checked ~= nil and "TickBox" or "Button", speechRole = checked ~= nil, value = checked,
                    activate = true, enabled = read(object, "IsEnabled") ~= false }, { control = object })
            end
            walk(alchemy, function(object)
                local name, kind = read(object, "Name"), class(object)
                if name == "AvailableRecipesButton" then button(object, "recipes"); return true end
                if name == "SortToggleButton" then
                    button(object, "recipes", host.translate("AlchemySort", "Sort")); return true
                end
                if name == "ExpandToggle" and kind:find("ToggleButton", 1, true) then
                    groups = groups + 1
                    local title = table.concat(lines(object), "")
                    group = add({ key = "alchemy/group/" .. groups, label = title ~= "" and title or "?", stop = "recipes",
                        expandable = true, expanded = read(object, "IsChecked") == true, activate = true },
                        { control = object, toggle = true })
                    return true
                end
                if name == "EntryRoot" and kind:find("ContentControl", 1, true) then
                    local dc = read(object, "DataContext")
                    local press = find(object, function(o) return class(o):match("%.Button$") ~= nil or class(o) == "Button" end, 200)
                    local recipe = table.concat(lines(object), ", ")
                    if recipe == "" or not press then return true end
                    local parts = { recipe }
                    if dc and read(dc, "IsNew") == true then parts[#parts + 1] = host.translate("AlchemyNew", "new") end
                    if dc and read(dc, "CanBeCrafted") == false then
                        parts[#parts + 1] = host.translate("AlchemyMissing", "missing ingredients")
                    end
                    add({ key = "alchemy/recipe/" .. tostring(dc and id(dc) or recipe), label = table.concat(parts, ", "),
                        stop = "recipes", parent = group, selected = (selectedId ~= nil and dc ~= nil and id(dc) == selectedId) or nil,
                        activate = true }, { control = press, command = press })
                    return true
                end
                if name == "RecipesList" or name == "RecipesScrollList" then return end
                if kind:find("ListBoxItem", 1, true) then
                    local label = table.concat(lines(object), ", ")
                    if label ~= "" then
                        add({ key = "alchemy/pick/" .. label, label = label, stop = "craft",
                            selected = read(object, "IsSelected") == true or nil, activate = true,
                            enabled = read(object, "IsEnabled") ~= false }, { select = object })
                    end
                    return true
                end
                if kind:find("Button", 1, true) or kind:find("CheckBox", 1, true) then button(object, "craft"); return true end
                if kind:find("TextBlock", 1, true) then
                    local line = host.renderedText(object)
                    if line and line ~= "" and not line:match("^[%s%p]+$") then
                        -- An ingredient is drawn in parts: its kind ("Salt:"), its name, its count
                        -- ("0/1"). They are one line, as a sighted player reads it.
                        local last = lastText and entriesByKey[lastText]
                        if last and last.label:match(":$") then
                            last.label = last.label .. " " .. line
                        elseif last and line:match("^%d+%s*/%s*%d+$") then
                            last.label = last.label .. ", " .. line
                        else
                            lastText = add({ key = "alchemy/text/" .. line, label = line, stop = "craft", role = "Text" },
                                { passive = true, control = object })
                        end
                    end
                    return true
                end
                if kind:find("Button", 1, true) then lastText = nil end
            end, 20000, 96)
            if groups == 0 then
                add({ key = "alchemy/empty", label = text(EMPTY) or "Empty", stop = "recipes", role = "Text" },
                    { passive = true, control = alchemy })
            end
        elseif page then
            add({ key = "page/unsupported", label = host.translate("InventoryPageUnsupported",
                "This page cannot be used from the keyboard yet"), stop = "page", role = "Text" },
                { passive = true, control = root })
        end
        if buttons.CloseButton then
            snapshot.back = add({ key = "button/close", label = text(CLOSE) or "Close", stop = "actions",
                activate = true }, { control = buttons.CloseButton })
        end
        if #snapshot.entries == 0 then return nil, "character panel opening" end
        -- The graph takes each Tab stop as one run and refuses a stop met again (as on the
        -- generic panels, 2026-11-29): the spellbook's counters and texts sit between its
        -- groups. Stops keep the order they first appear in; rows keep their order inside one.
        do
            local order, byStop = {}, {}
            for _, row in ipairs(snapshot.entries) do
                local stop = row.stop or false
                if not byStop[stop] then byStop[stop] = {}; order[#order + 1] = stop end
                byStop[stop][#byStop[stop] + 1] = row
            end
            local out = {}
            for _, stop in ipairs(order) do for _, row in ipairs(byStop[stop]) do out[#out + 1] = row end end
            snapshot.entries = out
        end
        snapshot.initialKey = snapshot.initialKey or (not onSheet and slots[1] and "slot/" .. (enum(read(slots[1].slot, "SlotType")) or "?"))
            or snapshot.entries[1].key
        if not entriesByKey[snapshot.initialKey] then snapshot.initialKey = snapshot.entries[1].key end
        -- The bags change when the player acts or the game's focus moves, as on the pad (SETTLED);
        -- an item the game moves by itself is heard at the host's one-second reread. While a
        -- context menu Backspace asked for has yet to open, every scan reads, to find it.
        snapshot.mark = function() return menuRequest == nil and "" or nil end
        return snapshot, bindings
    end

    -- Arrows only scroll the row into view; Enter does what the game's click does (a double
    -- click for an inventory item, UseGameObject); Backspace raises the right click's
    -- ContextMenuOpening on the row's cell and opens the menu Noesis names, if the game did not.
    function S.perform(binding, action, previous, key)
        local api = host.api()
        if binding.menuClose then
            if action == "focus" then return true end
            return api.SetControlValue(binding.menuClose, "IsOpen", false)
        end
        if binding.menuItem then
            if action == "focus" then
                api.FocusControl(binding.menuItem, nil, binding.menuItem, previous)
                return true
            end
            if action ~= "activate" or binding.enabled == false then return false end
            local item = binding.menuItem
            if class(item):find("Button", 1, true) then return api.Activate(item) end
            -- A row with a Command runs it natively with its own boxed parameter, as its click
            -- would (Ext.Graph.RunCommand). A raised mouse click did nothing on the world
            -- object's menu (2026-12-04: Noesis clicks a MenuItem only under a real pointer), and
            -- the parameter read into Lua came back unboxed, which the game's command refused.
            if api.RunCommand and read(item, "Command") ~= nil then return api.RunCommand(item) end
            return api.ClickControl(item)
        end
        if action == "focus" then
            if binding.list and binding.model then api.ScrollItemIntoView(binding.list, binding.model) end
            return true
        end
        if action == "secondary" then
            local source = binding.container or binding.control
            if not source or not api.OpenContextMenu then return false end
            -- The cell under the pointer: the deepest element with a ContextMenu, else the row.
            local cell = find(source, function(object) return read(object, "ContextMenu") ~= nil end, 600) or source
            local handled, target = api.OpenContextMenu(cell)
            if host.log then host.log("context menu opening handled=" .. tostring(handled) .. " target=" .. tostring(target)) end
            if not handled then
                local menu = target and read(target, "ContextMenu")
                if not menu then return false end
                if not api.SetControlValue(menu, "PlacementTarget", target) then return false end
                if not api.SetControlValue(menu, "IsOpen", true) then return false end
            end
            menuRequest = { key = key, deadline = now() + MENU_WAIT }
            return true
        end
        -- An alchemy group opens and closes with its ExpandToggle, whose IsChecked shows its list:
        -- its click first, then the value itself. Live 2026-12-12 each worked once and failed
        -- another time (the click left it shut; SetControlValue refused the Nullable<Bool>).
        if binding.toggle and (action == "expand" or action == "collapse" or action == "activate") then
            local open = read(binding.control, "IsChecked") == true
            local want = action == "expand" or (action == "activate" and not open)
            if open == want then return true end
            api.Activate(binding.control)
            if (read(binding.control, "IsChecked") == true) == want then return true end
            return api.SetControlValue(binding.control, "IsChecked", want)
        end
        if action ~= "activate" then return false end
        -- Inventory or Character Sheet: the layer's choice of what to read on the game's inventory
        -- page. From another page the inventory tab is clicked too.
        if binding.sheet ~= nil then
            sheetView, sheetSeen = binding.sheet, now()
            if binding.samePage then return true end
        end
        -- A recipe row's Button runs ChangeSelectedRecipe with its recipe natively (Ext.Graph.RunCommand):
        -- a raised click on it chose nothing, live 2026-12-12.
        if binding.command and api.RunCommand and read(binding.command, "Command") ~= nil then
            return api.RunCommand(binding.command)
        end
        if binding.select then
            if read(binding.select, "IsEnabled") == false then return false end
            return api.SetControlValue(binding.select, "IsSelected", true)
        end
        if binding.item then
            local command = read(binding.owner, "UseGameObject")
            if not command then return false end
            local ok, can = pcall(function() return command:CanExecute(binding.item) end)
            if ok and can == false then return false end
            return (pcall(function() command:Execute(binding.item) end))
        end
        local control = binding.control
        if not control or read(control, "IsEnabled") == false then return false end
        return api.Activate(control)
    end
    return S
end
return M
