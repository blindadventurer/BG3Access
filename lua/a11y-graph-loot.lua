-- Keyboard loot window: Container.xaml, x:Name ContainerWidget, ContextName ContainerInventory
-- (the host names widgets by ContextName first), data context gui::DCContainerInventory.
-- The slots are icons, so names come from the view models, not the visual tree:
--   DataContext.CurrentPlayer.ContainerInventoryList[]   the open containers (Name, EntityUUID)
--     .LootInventory.Slots[]                              ls.VMInventorySlot (Index, Object)
--       .Object                                           ls.VMItem (Name, Description, Count,
--                                                         Gold, IsStolen, EntityUUID, Stats)
--   DataContext.TakeItemCommand.ActionCommand(item VM)    what double-clicking a slot does
--   DataContext.TakeAllAndCloseCommand.ActionCommand()    the Take all button (UITakeAll)
-- Facts from ref/bg3 Game/Container.lua (verified there on 2026-09-24), checked against the
-- current Container.xaml and DataTemplates.xaml (slot MouseDoubleClick) on 2026-11-19. Escape is left to
-- the game (UICancel closes the window); Space stays the graph's description reader.
--
-- Controller twins, followed (the game drives them; the graph presses nothing and takes no key):
--   Container_c.xaml   x:Name Container_c, the same ContextName and DCContainerInventory. One
--                      container at a time: containerName shows UIData.CurrentContainer, the
--                      others are a strip of icons nobody can focus (ContainerHeaderList).
--                      ContainerListBox holds its slots, a 7 x 5 LSGrid of ListBoxItems whose
--                      DataContext is the slot (VMInventorySlot) and whose CellRoot carries the
--                      item (DataContext Object), which is what the widget's FocusedElement points
--                      at. PlayerInvToggle (UITabNext) shows the selected character's own bag
--                      beside it, CharacterListBox, the same way. The prompts are LSButtons with a
--                      BoundEvent and a translated Tag; CancelMultiSelectButton shows only while
--                      several items are being picked (ls:MultiSelect.IsEnabled on a list).
--   Pickpocket_c.xaml  x:Name Pickpocket_c, ContextName Pickpocket, DCPickpocket: a near copy,
--                      with the victim's Container in place of the container list.
--
-- The other item screens, read here because they are grids of the same item view models:
--   MakeCamp_c.xaml      the keyboard's x:Name MakeCamp and ContextName; told apart by
--                        MakeCampHolder. SuppliesView lists PartyCampSupplies.Slots, ListBoxItems
--                        whose DataContext is the slot (Object, SelectedAmount); A toggles the
--                        focused one (IsSelected). The total is SelectedSuppliesAmount of
--                        CurrentPlayer.RequiredPartySupplies. The keyboard camp stays with the
--                        gamepad reader, which speaks its totals.
--   RewardPanel.xaml, RewardPanel_c.xaml  ContextName RewardPanel, ls:DCRewardPanel: QuestName,
--                        QuestDescription, MandatoryTreasure over MandatoryItems.Slots (always
--                        received), OptionalTreasure over OptionalItems (choose up to
--                        MaxSelectedItems; the chosen ones are in SelectedItems). The keyboard
--                        page presses an optional item's LSButton (ToggleOptionalItemCommand) and
--                        CloseButton (GetRewardsAndClose); on the pad the game does it,
--                        SelectItemButton (A) and AcceptSelectionButton (UIEndTurn).
--   Trade_c.xaml         x:Name Trade_c, ContextName Trade. A carousel of Trade and Barter
--                        (TradingModeCarouselList); cells are SlotRoot Grids whose DataContext is
--                        the item (TradePrice), under TraderInventoryContainer, PanelsContainer
--                        (the party), PlayerOffer and TraderOffer. The gold: TradePartyGold,
--                        TraderInventoryGold, CharacterOfferGold, TraderOfferGold.
local M = {}
M.WIDGETS = { ContainerInventory = true, ContainerWidget = true, RewardPanel = true }
M.CONTROLLER = { Container_c = true, Pickpocket_c = true, MakeCamp = "MakeCampHolder", RewardPanel_c = true,
    Trade_c = true }
local TAKE_ALL = "h1cc89290gfa2eg406cg9e5bg75a612b65633"

function M.new(ui)
    local read = ui.read
    local L = {}
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    local function list(object, name)
        local collection = object and read(object, name)
        local out = {}
        if not collection then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 2048 then error("Loot slot limit exceeded") end
        for i = 1, count do
            local value = collection[i]
            if value ~= nil then out[#out + 1] = value end
        end
        return out
    end
    local function number(value)
        value = tonumber(value)
        if not value then return nil end
        if value == math.floor(value) then return string.format("%d", value) end
        return string.format("%.1f", value)
    end

    -- Command objects are the stock SE Noesis bindings; Ext.Graph has no
    -- parameterised command call. A missing or refusing command is not dispatched.
    function L.execute(owner, name, parameter)
        local holder = owner and read(owner, name)
        local command = holder and read(holder, "ActionCommand")
        if not command then return false end
        local ok, can = pcall(function() return command:CanExecute(parameter) end)
        if ok and can == false then return false end
        return (pcall(function() command:Execute(parameter) end))
    end

    local function itemLabel(item)
        local itemName = ui.text(read(item, "Name")) or ui.translate("Item", "item")
        local count = tonumber(read(item, "Count")) or 1
        local label = count > 1 and ui.format("LootItemCount", "%s, quantity %s", itemName, count) or itemName
        if read(item, "IsStolen") == true then label = label .. ", " .. ui.translate("Stolen", "stolen") end
        return label, count
    end
    local function itemDetails(item)
        local details = {}
        local description = ui.text(read(item, "Description"))
        if description and not description:find("%[%d+%]") then details[#details + 1] = description end
        local gold = number(read(item, "Gold"))
        if gold then details[#details + 1] = ui.format("LootValue", "Value in gold: %s", gold) end
        local stats = read(item, "Stats")
        local weight = stats and read(stats, "Weight")
        weight = weight and number(read(weight, "Value"))
        if weight then details[#details + 1] = ui.format("LootWeight", "Weight: %s kg", weight) end
        return #details > 0 and table.concat(details, ". ") or nil
    end
    local function id(object) return tostring(object) end

    -- The controller twin: the game's cursor walks the cells, the graph says where it is. Cells
    -- come from the realized lists, empty ones included, so the d-pad is heard on every step.
    local function follow(widget, model)
        local root = widget.object
        local player = read(model, "CurrentPlayer")
        local lists, prompts, texts, multi = {}, {}, {}, false
        ui.walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), ui.class(object)
            local side = parent and lists[id(parent)]
            if name == "ContainerListBox" or name == "CharacterListBox" then
                local list = { side = name == "ContainerListBox" and "container" or "character", cells = {} }
                lists[#lists + 1], lists[id(object)] = list, list
                return
            end
            if side then
                lists[id(object)] = side
                if kind:find("ListBoxItem", 1, true) then
                    side.cells[#side.cells + 1] = object
                    return true
                end
                return
            end
            if name == "containerName" then texts.container = ui.text(read(object, "Text")); return true end
            if name == "CancelMultiSelectButton" then multi = true end
            local event = read(object, "BoundEvent")
            if event and kind:find("Button", 1, true) then
                -- PlayerInvToggle keeps its caption on the hint inside it.
                local caption = ui.text(read(object, "Tag"))
                if not caption then
                    pcall(ui.walk, object, function(child)
                        caption = caption or ui.text(read(child, "Tag"))
                        return caption ~= nil
                    end, 64, 8)
                end
                if caption then
                    prompts[#prompts + 1] = { object = object, label = caption, event = event, name = name,
                        checked = kind:find("Toggle", 1, true) and read(object, "IsChecked") or nil }
                end
                return true
            end
        end, 12000, 96)
        local current = player and read(player, "UIData")
        current = current and read(current, "CurrentContainer")
        local containers = list(player, "ContainerInventoryList")
        local place
        for c, container in ipairs(containers) do
            if current and id(container) == id(current) then place = c end
        end
        local name = texts.container or (current and ui.text(read(current, "Name")))
        local victim = read(model, "Container")
        name = name or (victim and ui.text(read(victim, "Name"))) or ui.translate("Loot", "Loot")
        local character = player and read(player, "SelectedCharacter")
        -- The title is the container's name: opening on the player's bag or a prompt names that side.
        local snapshot = { key = "Loot", entries = {}, titleStop = "container", stopTitles = {
            container = name,
            character = character and ui.text(read(character, "Name")) or ui.translate("h283ce3cbg6733g4d4fgb15ag88eaac9d99fa", "Inventory"),
            actions = ui.translate("LootActions", "Actions") },
            title = #containers > 1 and place and ui.format("LootContainerOf", "%s, %s", name,
                ui.format("PositionOf", "%s of %s", place, #containers)) or name,
            -- Moving and taking change cells, not the screen; another container or bag is a new one.
            context = table.concat({ widget.name, id(root), id(model), id(current or victim), id(character) }, ":") }
        local bindings = {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            if row.enabled == nil then row.enabled = true end
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
        end
        for _, side in ipairs(lists) do
            for i, cell in ipairs(side.cells) do
                local slot = read(cell, "DataContext")
                local item = slot and read(slot, "Object")
                local selected = multi and read(cell, "IsSelected") == true or nil
                if item then
                    local key = "item/" .. side.side .. "/" .. tostring(read(item, "EntityUUID") or i)
                    if bindings[key] then key = key .. "/" .. i end
                    add({ key = key, label = (itemLabel(item)), stop = side.side, selected = selected },
                        { passive = true, container = cell, model = item, description = itemDetails(item) })
                else
                    add({ key = "empty/" .. side.side .. "/" .. i, label = ui.translate("LootEmpty", "Empty"),
                        stop = side.side, role = "Text", selected = selected }, { passive = true, container = cell })
                end
            end
        end
        for i, prompt in ipairs(prompts) do
            local key = "button/" .. tostring(prompt.name or i)
            if not bindings[key] then
                -- A prompt is pressed on the pad, never by the graph: name the button.
                add({ key = key, label = prompt.label, stop = "actions", selected = prompt.checked == true or nil,
                    value = ui.buttonName and ui.buttonName(prompt.event) or nil }, { passive = true, control = prompt.object })
            end
        end
        if #snapshot.entries == 0 then return nil, "loot window opening" end
        -- Nothing left on the container's side, by the slots its list is bound to: they are right
        -- from the window's first frame, while the cells and the game's cursor come later (probe,
        -- 2026-12-03). Said while the cursor is on nothing (a11y-graph-nav.lua).
        local holds = false
        for _, slot in ipairs(list(current and read(current, "LootInventory"), "Slots")) do
            if read(slot, "Object") ~= nil then holds = true; break end
        end
        if current and not holds then snapshot.emptyText = ui.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty") end
        return snapshot, bindings
    end

    -- Sentences, without doubling the punctuation a part already ends with.
    local function sentences(parts)
        local out
        for _, part in ipairs(parts) do
            if part then out = out and (out .. (out:find("[%.!?…:]$") and " " or ". ") .. part) or part end
        end
        return out
    end
    local function rendered(object) return object and ui.renderedText(object) or nil end
    -- A screen's prompts: each button the game binds, its caption and the pad button it raises.
    local function prompt(add, bindings, object, name, held)
        local caption = ui.label(object)
        if not caption then return end
        local key = "button/" .. tostring(name or read(object, "BoundEvent") or caption)
        if bindings[key] then return end
        local pad = ui.buttonName and ui.buttonName(held or read(object, "BoundEvent")) or nil
        if pad and held then pad = ui.format("PadHold", "hold %s", pad) end
        add({ key = key, label = caption, stop = "actions", value = pad,
            enabled = read(object, "IsEnabled") ~= false }, { passive = true, control = object })
    end
    local function screen(key, title, context)
        local snapshot = { key = key, title = title, entries = {}, context = context,
            stopTitles = { actions = ui.translate("LootActions", "Actions") } }
        local bindings = {}
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            if row.enabled == nil then row.enabled = true end
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
        end
        return snapshot, bindings, add
    end

    -- MakeCamp_c: the game's cursor walks the supplies, A picks one. The total is part of the
    -- screen's title, so a pick that changes it says the total again with the supply.
    local function camp(widget, model)
        local root = widget.object
        local cells, buttons, heading = {}, {}, nil
        ui.walk(root, function(object)
            local name, kind = read(object, "Name"), ui.class(object)
            if name == "SuppliesView" then
                ui.walk(object, function(child)
                    if ui.class(child):find("ListBoxItem", 1, true) then cells[#cells + 1] = child; return true end
                end, 4000, 32)
                return true
            end
            if name == "PanelHolder" and not heading then
                pcall(ui.walk, object, function(child)
                    if ui.class(child) == "TextBlock" then heading = rendered(child); return true end
                end, 64, 4)
            end
            if kind:find("Button", 1, true) then buttons[#buttons + 1] = object; return true end
        end, 12000, 96)
        local player = read(model, "CurrentPlayer")
        local have, need = number(read(model, "SelectedSuppliesAmount")), number(player and read(player, "RequiredPartySupplies"))
        local total = have and need and ui.format("CampSupplies", "supplies %s of %s", have, need) or nil
        local enough = have and need and (tonumber(have) >= tonumber(need)
            and ui.translate("EnoughForALongRest", "enough for a long rest")
            or ui.translate("NotEnoughForALongRest", "not enough for a long rest")) or nil
        local title = sentences({ heading or ui.translate("h4d361898g4acdg4b43ga2c0gc699fdcace74", "Camp"),
            total and (total .. ", " .. enough) or nil })
        local snapshot, bindings, add = screen("Camp", title,
            table.concat({ widget.name, id(root), id(model), tostring(have), tostring(need) }, ":"))
        snapshot.stopTitles.supplies = heading
        for i, cell in ipairs(cells) do
            local slot = read(cell, "DataContext")
            local item = slot and read(slot, "Object")
            local selected = read(cell, "IsSelected") == true or nil
            if item then
                local key = "item/supplies/" .. tostring(read(item, "EntityUUID") or i)
                if bindings[key] then key = key .. "/" .. i end
                add({ key = key, label = (itemLabel(item)), stop = "supplies", selected = selected },
                    { passive = true, container = cell, model = item, description = itemDetails(item) })
            else
                add({ key = "empty/supplies/" .. i, label = ui.translate("LootEmpty", "Empty"), stop = "supplies",
                    role = "Text" }, { passive = true, container = cell })
            end
        end
        for _, object in ipairs(buttons) do prompt(add, bindings, object, read(object, "Name")) end
        if #cells == 0 then return nil, "camp opening" end
        return snapshot, bindings
    end

    -- The reward chooser, both layouts: what the quest gives, what to choose from, and the
    -- choice so far. On the keyboard Enter presses the real buttons; on the pad the game does.
    local function reward(widget, model, controller)
        local root = widget.object
        local sides, texts, buttons = {}, {}, {}
        local selected = {}
        for _, item in ipairs(list(model, "SelectedItems")) do selected[id(item)] = true end
        ui.walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), ui.class(object)
            local side = parent and sides[id(parent)]
            if name == "MandatoryTreasure" or name == "OptionalTreasure" then
                local entry = { side = name == "MandatoryTreasure" and "receive" or "choose", cells = {} }
                sides[#sides + 1], sides[id(object)] = entry, entry
                return
            end
            if side then
                sides[id(object)] = side
                local slot = read(object, "DataContext")
                local item = slot and read(slot, "Object")
                if item then
                    local button
                    pcall(ui.walk, object, function(child)
                        if ui.class(child):find("LSButton", 1, true) then button = child; return true end
                    end, 200, 24)
                    side.cells[#side.cells + 1] = { container = object, item = item, button = button }
                    return true
                end
                return
            end
            if name == "Title" or name == "QuestName" or name == "Description" or name == "YouReceive"
                or name == "Choose" or name == "ReceiveText" or name == "ChooseText" or name == "CharacterName" then
                texts[name] = rendered(object)
                return true
            end
            if kind:find("Button", 1, true) then buttons[#buttons + 1] = object; return true end
        end, 12000, 96)
        local quest = ui.text(read(model, "QuestName"))
        local about = ui.text(read(model, "QuestDescription"))
        local title = sentences({ texts.Title, texts.QuestName or quest, texts.Description or about })
            or ui.translate("RewardPanel", "Rewards")
        local snapshot, bindings, add = screen("RewardPanel", title,
            table.concat({ widget.name, id(root), id(model), tostring(controller) }, ":"))
        snapshot.stopTitles.receive = texts.YouReceive or texts.ReceiveText
        snapshot.stopTitles.choose = texts.Choose or texts.ChooseText
        for _, side in ipairs(sides) do
            for i, cell in ipairs(side.cells) do
                local key = "item/" .. side.side .. "/" .. tostring(read(cell.item, "EntityUUID") or i)
                if bindings[key] then key = key .. "/" .. i end
                local choose = side.side == "choose"
                local row = { key = key, label = (itemLabel(cell.item)), stop = side.side,
                    selected = choose and selected[id(cell.item)] == true or nil }
                if choose and not controller and cell.button then
                    -- Enter is the item's own button: ToggleOptionalItemCommand with its Object.
                    row.activate = true
                    add(row, { control = cell.button, container = cell.container, model = cell.item,
                        description = itemDetails(cell.item) })
                else
                    add(row, { passive = true, container = cell.container, model = cell.item,
                        description = itemDetails(cell.item) })
                end
                snapshot.initialKey = snapshot.initialKey or key
            end
        end
        if #snapshot.entries == 0 then return nil, "rewards opening" end
        if texts.CharacterName then
            add({ key = "receiver", label = texts.CharacterName, stop = "receiver", role = "Text" },
                { passive = true, control = root })
        end
        for _, object in ipairs(buttons) do
            local name = read(object, "Name")
            if controller then prompt(add, bindings, object, name)
            elseif name == "CloseButton" or name == "InventoryButton" then
                local caption = ui.label(object)
                if caption then
                    add({ key = "button/" .. name, label = caption, stop = "actions", activate = true,
                        enabled = read(object, "IsEnabled") ~= false }, { control = object })
                end
            end
        end
        return snapshot, bindings
    end

    -- Trade_c: the game's cursor walks the trader's wares, the party's bags and the two offers.
    -- The gold on both sides is the screen's title: a sale says it again with the cell.
    local TRADE_SIDES = { TraderInventoryContainer = "trader", PanelsContainer = "party",
        PlayerOffer = "offer", TraderOffer = "traderOffer" }
    local TRADE_HELD = { BalanceOfferHolder = "ContextMenu" }
    local function trade(widget, model)
        local root = widget.object
        local sides, buttons, mode = {}, {}, nil
        ui.walk(root, function(object, _, parent)
            local name, kind = read(object, "Name"), ui.class(object)
            local side = parent and sides[id(parent)]
            if TRADE_SIDES[name] then
                local entry = sides[TRADE_SIDES[name]] or { side = TRADE_SIDES[name], cells = {} }
                if not sides[entry.side] then sides[#sides + 1], sides[entry.side] = entry, entry end
                sides[id(object)] = entry
                return
            end
            if side then
                sides[id(object)] = side
                if name == "SlotRoot" then side.cells[#side.cells + 1] = object; return true end
                return
            end
            if name == "TradingModeCarouselList" then
                pcall(ui.walk, object, function(child)
                    if ui.class(child):find("ListBoxItem", 1, true) then
                        if read(child, "IsSelected") == true then mode = ui.text(read(child, "Content")) or ui.label(child) end
                        return true
                    end
                end, 200, 16)
                return true
            end
            if kind:find("Button", 1, true) then buttons[#buttons + 1] = object; return true end
        end, 20000, 128)
        local gold = {}
        for _, field in ipairs({ "TradePartyGold", "TraderInventoryGold", "CharacterOfferGold", "TraderOfferGold" }) do
            gold[field] = number(read(model, field)) or "0"
        end
        local trader = read(model, "Trader")
        local traderName = trader and ui.text(read(trader, "Name"))
        local offers = (gold.CharacterOfferGold ~= "0" or gold.TraderOfferGold ~= "0")
            and ui.format("TradeOffers", "you offer %s gold, the trader offers %s gold", gold.CharacterOfferGold, gold.TraderOfferGold)
            or nil
        local title = sentences({ mode or ui.translate("h4d74c17cg64c1g4bbdgb6dag29a88b29bed2", "Trade"),
            ui.format("TradeGold", "your gold %s, the trader's gold %s", gold.TradePartyGold, gold.TraderInventoryGold), offers })
        local snapshot, bindings, add = screen("Trade", title, table.concat({ widget.name, id(root), id(model), tostring(mode),
            gold.TradePartyGold, gold.TraderInventoryGold, gold.CharacterOfferGold, gold.TraderOfferGold }, ":"))
        snapshot.stopTitles.trader = traderName or ui.translate("TradeTrader", "Trader")
        snapshot.stopTitles.party = ui.translate("h283ce3cbg6733g4d4fgb15ag88eaac9d99fa", "Inventory")
        snapshot.stopTitles.offer = ui.translate("TradeYourOffer", "Your offer")
        snapshot.stopTitles.traderOffer = ui.translate("TradeTraderOffer", "The trader's offer")
        for _, side in ipairs(sides) do
            for i, cell in ipairs(side.cells) do
                local item = read(cell, "DataContext")
                if item then
                    local key = "item/" .. side.side .. "/" .. tostring(read(item, "EntityUUID") or i)
                    if bindings[key] then key = key .. "/" .. i end
                    local price = number(read(item, "TradePrice"))
                    add({ key = key, label = (itemLabel(item)), stop = side.side,
                        value = price and ui.format("TradePrice", "%s gold", price) or nil },
                        { passive = true, container = cell, model = item, description = itemDetails(item) })
                end
            end
        end
        for _, object in ipairs(buttons) do
            local name = read(object, "Name")
            if read(object, "BoundEvent") ~= nil or TRADE_HELD[name] then prompt(add, bindings, object, name, TRADE_HELD[name]) end
        end
        if #snapshot.entries == 0 then return nil, "trade opening" end
        return snapshot, bindings
    end

    function L.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "loot model unavailable" end
        local rootName = tostring(read(root, "Name") or "")
        if rootName == "MakeCamp" then return camp(widget, model) end
        if rootName == "RewardPanel" or rootName == "RewardPanel_c" then return reward(widget, model, rootName == "RewardPanel_c") end
        if rootName == "Trade_c" then return trade(widget, model) end
        if M.CONTROLLER[rootName] then return follow(widget, model) end
        local containers = list(read(model, "CurrentPlayer"), "ContainerInventoryList")
        if #containers == 0 then return nil, "loot window opening" end
        local snapshot = { key = "Loot", entries = {}, stopTitles = {}, repeatNavigation = true }
        local bindings, signature = {}, { token(widget.name), token(root), token(model) }
        local function add(row, binding)
            row.role = row.role or "Button"
            row.speechRole = false
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            binding.enabled = row.enabled ~= false
            signature[#signature + 1] = token(row.key) .. token(row.label) .. token(row.enabled)
        end
        local names = {}
        for c, container in ipairs(containers) do
            local name = ui.text(read(container, "Name")) or ui.translate("Loot", "Loot")
            names[#names + 1] = name
            local stop = "container/" .. c
            snapshot.stopTitles[stop] = name
            local items = 0
            for s, slot in ipairs(list(read(container, "LootInventory"), "Slots")) do
                local item = read(slot, "Object")
                if item then
                    items = items + 1
                    local label, count = itemLabel(item)
                    local description = itemDetails(item)
                    local id = read(item, "EntityUUID")
                    local key = "item/" .. c .. "/" .. tostring(id or read(slot, "Index") or s)
                    if bindings[key] then key = key .. "/" .. s end
                    add({ key = key, label = label, stop = stop, activate = true },
                        { command = "TakeItemCommand", owner = model, parameter = item, description = description })
                    signature[#signature + 1] = token(item) .. token(count)
                    if not snapshot.initialKey then snapshot.initialKey = key end
                end
            end
            if items == 0 then
                add({ key = "empty/" .. c, label = ui.translate("LootEmpty", "Empty"), stop = stop,
                    role = "Text" }, { passive = true, control = root })
            end
        end
        snapshot.title = #names == 1 and names[1] or ui.translate("Loot", "Loot")
        add({ key = "takeAll", label = ui.translate(TAKE_ALL, "Take all"), stop = "actions",
            activate = true }, { command = "TakeAllAndCloseCommand", owner = model })
        snapshot.stopTitles.actions = ui.translate("LootActions", "Actions")
        snapshot.initialKey = snapshot.initialKey or "takeAll"
        snapshot.context = table.concat(signature)
        return snapshot, bindings
    end
    return L
end
return M
