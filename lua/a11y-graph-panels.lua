-- Keyboard panels read from their view models (Game.pak XAML extracted 2026-11-28).
-- Each panel is a small adapter: WIDGETS (ContextName or x:Name), present(widget) when the
-- widget can sit in the tree hidden, and inspect(widget) -> snapshot, bindings. Enter runs the
-- command the panel's own mouse gesture runs, with the same parameter; nothing is decided
-- for the player. None of this has been driven in the game yet.
--
-- On the pad the same readers follow the controller twins (a11y-graph-host.lua followedBy): the
-- game drives the page, its focus picks the row, and the graph presses nothing. A twin's
-- prompts (LSButtons with a BoundEvent and a translated Tag) are listed with the pad button
-- they raise. A string names an element only the controller layout has, where both layouts
-- keep one x:Name (ModBrowserSplashScreen, ModioSignIn). The trade, camp, reward, pickpocket,
-- split and examine twins belong to the loot and inventory adapters, which read them as grids.
local M = {}
M.CONTROLLER = { Trade_c = true, MakeCamp = "MakeCampHolder", RewardPanel_c = true, SplitItem_c = 9, Examine_c = 5, JournalMap_c = true, Combine_c = true, LearnSpells_c = true, TadpolePowersTree_c = true,
    Insert_c = true, Sort_c = true, ExamineSurfaces_c = true, PinnedTooltips_c = true, PartyLineActive_c = true,
    ModBrowserHome_c = true, ModBrowserInstalled_c = true, ModBrowser_c = true, AccountManagement_c = true,
    ModBrowserSplashScreen = "ModioPrivacyBtn", ModioSignIn = "rootPanel",
    -- The first start: Eula_c keeps the keyboard page's x:Name, and only it names CurrentUser
    -- (the keyboard Eula names a Title too, seen live 2026-12-12).
    Eula = "CurrentUser", GammaCalibration_c = true, HDRCalibration_c = true }
-- The followed screens that change only when the player acts (a11y-graph-host settledScreen).
M.SETTLED = { Trade_c = true, Combine_c = true }

function M.new(ui)
    local read, walk, class, text = ui.read, ui.walk, ui.class, ui.text
    local P = {}
    local function token(value)
        value = tostring(value or "")
        return #value .. ":" .. value
    end
    local function list(object, name)
        local collection = object and (name and read(object, name) or object)
        local out = {}
        if not collection or type(collection) == "string" then return out end
        local ok, count = pcall(function() return #collection end)
        if not ok or type(count) ~= "number" then return out end
        if count > 2048 then error("Panel collection limit exceeded") end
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
    -- A slider's value to as many decimals as its own step, so every press is heard: the
    -- gamma slider moves by 0.01, and one decimal said "1.0" for five presses in a row.
    local function sliderNumber(value, step)
        value, step = tonumber(value), tonumber(step)
        if not value then return nil end
        local places = 1
        if step and step > 0 and step < 1 then places = math.min(3, math.ceil(-math.log(step, 10) - 1e-9)) end
        if step and step >= 1 then places = 0 end
        local s = string.format("%." .. places .. "f", value)
        if places > 0 then s = s:gsub("0+$", ""):gsub("%.$", "") end
        if s == "-0" then s = "0" end
        return s
    end
    local function words(root, skipButtons, cap, depth)
        local out = {}
        if not root then return out end
        walk(root, function(o)
            if o ~= root and skipButtons and class(o):find("Button", 1, true) then return true end
            if class(o) == "TextBlock" then
                local s = ui.renderedText(o)
                if s and s ~= "" and s ~= "[ForceUpdate]" and not s:match("^[%s%p]+$") then out[#out + 1] = s end
                return true
            end
        end, cap or 2048, depth or 40)
        return out
    end
    local function named(root, wanted)
        local found = {}
        walk(root, function(o)
            local id = read(o, "Name")
            if id and wanted[id] and not found[id] then found[id] = o end
        end, 12000, 64)
        return found
    end
    -- Stock SE Noesis command holders (ActionCommand), as the loot window uses them.
    function P.execute(owner, name, parameter)
        local holder = owner and read(owner, name)
        local command = holder and (read(holder, "ActionCommand") or holder)
        if not command or type(command) ~= "userdata" and type(command) ~= "table" then return false end
        local ok, can = pcall(function() return command:CanExecute(parameter) end)
        if ok and can == false then return false end
        return (pcall(function() command:Execute(parameter) end))
    end
    local function run(owner, name, parameter)
        return function() return P.execute(owner, name, parameter) end
    end
    -- Space: the game's own card (an item's LSTooltip) instead of the bare description. The
    -- element with the ToolTip is searched only when Space is pressed (H.tooltip runs
    -- findTooltip), inside a known control, or inside the first element bound to a model.
    local function tipInside(owner)
        local found
        if owner then
            -- The host's walk raises past its cap; a tooltip search must not.
            pcall(walk, owner, function(o)
                if found then return true end
                if read(o, "ToolTip") ~= nil then found = o; return true end
            end, 600, 32)
        end
        return found
    end
    local function tipFinder(owner) return function() return tipInside(owner) end end
    local function modelTipFinder(root, model)
        return function()
            local holder, want = nil, tostring(model)
            pcall(walk, root, function(o)
                if holder then return true end
                if tostring(read(o, "DataContext")) == want then holder = o; return true end
            end, 12000, 96)
            return tipInside(holder)
        end
    end
    local function itemRow(item)
        local name = text(read(item, "Name")) or ui.translate("Item", "item")
        local count = tonumber(read(item, "Count")) or 1
        local label = count > 1 and ui.format("LootItemCount", "%s, quantity %s", name, count) or name
        if read(item, "IsStolen") == true then label = label .. ", " .. ui.translate("Stolen", "stolen") end
        local value = number(read(item, "Gold")) or number(read(item, "Value"))
        local details = {}
        local description = text(read(item, "Description"))
        if description and not description:find("%[%d+%]") then details[#details + 1] = description end
        local stats = read(item, "Stats")
        local weight = stats and read(stats, "Weight")
        weight = weight and number(read(weight, "Value"))
        if weight then details[#details + 1] = ui.format("LootWeight", "Weight: %s kg", weight) end
        return label, value, #details > 0 and table.concat(details, ". ") or nil
    end
    local function builder(key, title)
        local snapshot = { key = key, title = title, entries = {}, stopTitles = {}, repeatNavigation = true }
        local bindings, signature = {}, { token(key) }
        local function add(row, binding)
            if bindings[row.key] then row.key = row.key .. "/" .. (#snapshot.entries + 1) end
            row.role = row.role or "Button"
            row.speechRole = false
            binding.enabled = row.enabled ~= false
            snapshot.entries[#snapshot.entries + 1], bindings[row.key] = row, binding
            signature[#signature + 1] = token(row.key) .. token(row.label) .. token(row.value) .. token(row.enabled)
            return row
        end
        local function finish(extra)
            -- The graph takes each Tab stop as one run: a stop met again after another one is
            -- a duplicate, and the whole page then fails to build ("empty graph", the mod
            -- manager on 2026-11-29). Entries keep their order inside a stop; stops keep the
            -- order in which they first appear.
            local order, byStop = {}, {}
            for _, row in ipairs(snapshot.entries) do
                local s = row.stop or false
                if not byStop[s] then byStop[s] = {}; order[#order + 1] = s end
                byStop[s][#byStop[s] + 1] = row
            end
            if #order > 1 then
                local out = {}
                for _, s in ipairs(order) do
                    for _, row in ipairs(byStop[s]) do out[#out + 1] = row end
                end
                snapshot.entries = out
            end
            signature[#signature + 1] = token(extra)
            snapshot.context = table.concat(signature)
            if not snapshot.initialKey and snapshot.entries[1] then snapshot.initialKey = snapshot.entries[1].key end
            return snapshot, bindings
        end
        return snapshot, add, finish
    end
    -- A button the panel authored: its rendered caption, else a game handle.
    local function control(add, object, key, stop, fallback, extra)
        if not object or read(object, "IsVisible") == false then return end
        local label = words(object)[1] or (fallback and text(fallback))
        if not label then return end
        local row = { key = key, label = label, stop = stop, activate = true, enabled = read(object, "IsEnabled") ~= false }
        for k, v in pairs(extra or {}) do row[k] = v end
        return add(row, { control = object, tooltipControl = object })
    end
    -- The controller twin of a page (M.CONTROLLER): the game drives it and the graph follows.
    local function twin(root) return ui.twinClaim(M.CONTROLLER, root) ~= nil end
    -- A twin's prompt is pressed on the pad, never by the graph: its caption and the button.
    local function prompt(add, object, key, stop, held)
        local label = (ui.label and ui.label(object)) or words(object)[1]
        if not label then return end
        local row = { key = key, label = label, stop = stop or "actions", enabled = read(object, "IsEnabled") ~= false,
            value = ui.promptValue(object, held) }
        if class(object):find("Toggle", 1, true) then row.selected = read(object, "IsChecked") == true or nil end
        return add(row, { passive = true, control = object })
    end
    -- A cell drawn as an icon is named by its view-model: an inventory slot's item, an item
    -- itself, or a tadpole power (ls:VMTadpolePower, State Hidden, Disabled, Enabled, Active).
    local POWER_STATE = { Hidden = { "TadpolePowerHidden", "locked" }, Disabled = { "TadpolePowerUnreachable", "not reachable yet" },
        Enabled = { "TadpolePowerAvailable", "can be unlocked" }, Active = { "TadpolePowerActive", "unlocked" } }
    local function modelLabel(dc)
        if dc == nil or type(dc) == "string" then return nil end
        local item = read(dc, "Object")
        if item then return (itemRow(item)) end
        local power = read(dc, "Power")
        if power then
            local name = text(read(power, "DisplayName")) or text(read(power, "Name"))
            local state = POWER_STATE[tostring(read(dc, "State"))]
            return name and state and ui.format("PanelRowState", "%s, %s", name, ui.translate(state[1], state[2])) or name
        end
        if read(dc, "EntityUUID") ~= nil or read(dc, "EntityHandle") ~= nil then return (itemRow(dc)) end
    end

    -- Trade.xaml (x:Name Trade, ContextName Trade), data context ls DCTrade:
    --   Mode "Trade" | "Barter"; TradePartyGold, TraderInventoryGold, PriceModifierPercentage,
    --   CharacterOfferGold, TraderOfferGold; TraderInventory.Slots, PartyCharacterInventories[]
    --   (Name, Inventory.Gold, Inventory.Slots), CharacterOffer.Slots, TraderOffer.Slots.
    --   A slot's double click: TradeItemCommand(Object) in Trade mode, MoveTradeItem(Object)
    --   in Barter mode, UseGameObject(Object) for a bag (Object.Inventories not empty).
    --   Buttons: TradeBarterToggleBtn (SetTradeMode), BalanceBtn (BalanceTrade), BarterBtn
    --   (FinishBarter), TradeButton (FinishTrade), WaresButton (SellWares), TradeCloseBtn.
    local TRADE_BUTTONS = { TradeBarterToggleBtn = true, BalanceBtn = true, BarterBtn = true,
        TradeButton = true, WaresButton = true, TradeCloseBtn = true }
    local TRADE_LABELS = { BalanceBtn = "hb0e3f01fg505eg43ffg87e0g088ea4853d46",
        TradeButton = "h4d74c17cg64c1g4bbdgb6dag29a88b29bed2", BarterBtn = "hdfe9a22fg1d5ag4132g9d91g716029f5d66f",
        WaresButton = "h592bb99bg5f52g4042ga35eg5382daa71bdb", TradeCloseBtn = "h6fefa28bg2149g4cacga071gd95b236b2d0b" }
    -- The controller pages (Trade_c, MakeCamp_c, ...) share the ContextName; only the
    -- keyboard page, told by its x:Name, is read here.
    local function keyboardPage(name)
        return function(widget) return read(widget.object, "Name") == name end
    end
    -- Trade_c, the pad's twin, is read here too, from the page itself rather than the model: its
    -- grids show the model's slots filtered by the tab and sorted, and the party's come from each
    -- member's TradeInventories (merged), not Inventory.Slots, so model rows listed the party as
    -- empty and never met the cursor (heard 2026-12-07: the d-pad in the party's bag repeated the
    -- bag's header). Each SlotRoot cell the page shows is a row, its DataContext the item or
    -- nothing (an empty cell), under the list it sits in: TraderInventoryContainer, PlayerOffer,
    -- TraderOffer, or a member's Expander SingleInventoryRoot, whose ExpanderButton header (name
    -- in CharacterName, weight in WeightDisplayControl) opens and closes the bag. The gold the
    -- keyboard lists as rows, a cursor the game drives never reaches, so there it heads the
    -- screen and the trader's goods, and the party's is said on each bag's header.
    -- Prompts: the buttons with a BoundEvent, and BalanceOfferHolder, held X (ContextMenu).
    local TRADE_LISTS = { TraderInventoryContainer = "trader", PlayerOffer = "offer", TraderOffer = "traderOffer" }
    local TRADE_HELD = { BalanceOfferHolder = "ContextMenu" }
    local trade = { WIDGETS = { Trade = true },
        present = function(widget) return read(widget.object, "Name") == "Trade" or twin(widget.object) end }
    function trade.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "trade model unavailable" end
        local follow = twin(root)
        local barter = tostring(read(model, "Mode")) == "Barter"
        local snapshot, add, finish = builder("Trade", ui.translate("Trade", "Trade"))
        local trader = read(model, "Trader")
        snapshot.stopTitles = { summary = ui.translate("TradeSummary", "Gold"),
            trader = text(trader and read(trader, "Name")) or ui.translate("TradeTrader", "Trader's goods"),
            offer = ui.translate("TradeYourOffer", "Your offer"), traderOffer = ui.translate("TradeTheirOffer", "Trader's offer"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local function money(key, fmtKey, fallback, value)
            value = number(value)
            if follow then return value and ui.format(fmtKey, fallback, value) or nil end
            if value then
                add({ key = key, label = ui.format(fmtKey, fallback, value), stop = "summary", role = "Text" },
                    { passive = true, control = root })
            end
        end
        local modeLabel = barter and ui.translate("TradeModeBarter", "Barter mode") or ui.translate("TradeModeTrade", "Trade mode")
        local modifier = number(read(model, "PriceModifierPercentage"))
        local prices = modifier and ui.format("TradePriceModifier", "Prices: %s%%", modifier) or nil
        local partyGold = money("gold/party", "TradePartyGold", "Party gold: %s", read(model, "TradePartyGold"))
        local traderGold = money("gold/trader", "TradeTraderGold", "Trader's gold: %s", read(model, "TraderInventoryGold"))
        local function heading(stop, line)
            if line then snapshot.stopTitles[stop] = snapshot.stopTitles[stop] .. ", " .. line end
        end
        if follow then
            local parts = { modeLabel, partyGold, traderGold, prices }
            local title = {}
            for _, part in ipairs(parts) do if part then title[#title + 1] = part end end
            snapshot.title = table.concat(title, ". ")
            heading("trader", traderGold)
        else
            add({ key = "mode", label = modeLabel, stop = "summary", role = "Text" }, { passive = true, control = root })
            if prices then
                add({ key = "prices", label = prices, stop = "summary", role = "Text" }, { passive = true, control = root })
            end
        end
        -- The price the trade asks (TradePrice, with the trader's modifier) where the game gives it.
        local function priced(item)
            local label, value, description = itemRow(item)
            value = number(read(item, "TradePrice")) or value
            if value then label = ui.format("TradeItemPrice", "%s, %s gold", label, value) end
            return label, description
        end
        if barter then
            heading("offer", money("gold/offer", "TradeOfferGold", "Your gold offered: %s", read(model, "CharacterOfferGold")))
            heading("traderOffer", money("gold/traderOffer", "TradeTraderOfferGold", "Trader's gold offered: %s", read(model, "TraderOfferGold")))
        end
        if follow then
            local empty = ui.translate("LootEmpty", "Empty")
            -- A member's bag header: the name and the weight the header shows, open or closed.
            local function header(area, button)
                local owner = area.character and read(area.character, "OwnerObject")
                local name, weight
                pcall(walk, button, function(o)
                    local id = read(o, "Name")
                    if id == "CharacterName" then name = ui.renderedText(o); return true end
                    if id == "WeightDisplayControl" then weight = words(o, false, 60, 16); return true end
                end, 400, 32)
                name = (owner and ui.characterName(owner)) or (name ~= "" and name) or ui.translate("Party", "Party")
                snapshot.stopTitles[area.stop] = name
                local label = name
                -- WeightDisplayTemplate: current weight, "/", maximum; words() drops the slash.
                if weight and #weight == 2 then
                    label = ui.format("PanelRowState", "%s, %s", name, ui.format("InventoryWeight", "Weight: %s of %s", weight[1], weight[2]))
                end
                -- The party's gold sits on the header, where it can be looked up again (asked
                -- 2026-12-07), and not in the bag's heading, which would say it twice there.
                if partyGold then label = ui.format("PanelRowState", "%s, %s", label, partyGold) end
                area.header = area.stop .. "/header"
                add({ key = area.header, label = label, stop = area.stop, expandable = true,
                    expanded = read(area.expander, "IsExpanded") ~= false }, { passive = true, control = button })
            end
            local areas, members, shown = {}, 0, 0
            walk(root, function(o, _, parent)
                local area = parent and areas[tostring(parent)]
                local id = read(o, "Name")
                if id == "SingleInventoryRoot" then
                    members = members + 1
                    area = { stop = "party/" .. members, expander = o, character = read(o, "DataContext"), cells = 0 }
                    snapshot.stopTitles[area.stop] = ui.translate("Party", "Party")
                elseif TRADE_LISTS[id] then
                    area = { stop = TRADE_LISTS[id], cells = 0 }
                end
                if area then areas[tostring(o)] = area end
                if area and area.expander and id == "ExpanderButton" then
                    shown = shown + 1
                    header(area, o)
                    return true
                end
                if id == "SlotRoot" then
                    if not area then return true end
                    shown, area.cells = shown + 1, area.cells + 1
                    local item = read(o, "DataContext")
                    if item ~= nil and type(item) ~= "string" then
                        local label, description = priced(item)
                        add({ key = area.stop .. "/" .. tostring(read(item, "EntityUUID") or area.cells), label = label,
                            stop = area.stop, parent = area.header },
                            { passive = true, control = o, model = item, description = description })
                    else
                        -- Keyed by the cell itself: the grid lists its focused cell last, so a count
                        -- would give an empty cell another key with every move.
                        add({ key = area.stop .. "/empty/" .. tostring(o), label = empty, stop = area.stop, role = "Text",
                            parent = area.header }, { passive = true, control = o })
                    end
                    return true
                end
                if not class(o):find("Button", 1, true) then return end
                if read(o, "BoundEvent") ~= nil or TRADE_HELD[id] then
                    prompt(add, o, "button/" .. tostring(id or read(o, "BoundEvent")), "actions", TRADE_HELD[id])
                end
                return true
            end, 20000, 128)
            -- The page opens a moment before its grids and gold are filled (2026-12-07: "Party
            -- gold: 0", then 383 a tenth of a second later); it is read once they are there.
            if shown == 0 then return nil, "trade page not built yet" end
            snapshot.initialKey = nil
            for _, row in ipairs(snapshot.entries) do
                if row.stop == "trader" then snapshot.initialKey = row.key break end
            end
            -- One screen per trade and mode, as the pad's inventory is: the rows' signature
            -- changes with every move (the A prompt says buy, sell or use for the cell under the
            -- cursor), and a changed screen is said again with its title, so the gold was repeated
            -- on every cell (heard 2026-12-07). Changed rows are still read where the cursor is.
            local found, bindings = finish()
            found.context = table.concat({ "Trade_c", tostring(root), tostring(model), tostring(barter) }, ":")
            return found, bindings
        end
        local function slots(collection, stop, prefix)
            local n = 0
            for s, slot in ipairs(list(collection, "Slots")) do
                local item = read(slot, "Object")
                if item then
                    n = n + 1
                    local label, description = priced(item)
                    local bag = #list(item, "Inventories") > 0
                    local command = bag and "UseGameObject" or (barter and "MoveTradeItem" or "TradeItemCommand")
                    local key = prefix .. "/" .. tostring(read(item, "EntityUUID") or read(slot, "Index") or s)
                    add({ key = key, label = label, stop = stop, activate = true },
                        { run = run(model, command, item), description = description, findTooltip = modelTipFinder(root, slot) })
                end
            end
            if n == 0 then
                add({ key = prefix .. "/empty", label = ui.translate("LootEmpty", "Empty"), stop = stop, role = "Text" },
                    { passive = true, control = root })
            end
            return n
        end
        if barter then
            slots(read(model, "CharacterOffer"), "offer", "offer")
            slots(read(model, "TraderOffer"), "traderOffer", "traderOffer")
        end
        slots(read(model, "TraderInventory"), "trader", "trader")
        for c, character in ipairs(list(model, "PartyCharacterInventories")) do
            local name = text(read(character, "Name")) or ui.translate("Party", "Party")
            local stop = "party/" .. c
            snapshot.stopTitles[stop] = name
            local inventory = read(character, "Inventory") or character
            slots(inventory, stop, "party/" .. c)
        end
        local found = named(root, TRADE_BUTTONS)
        for _, id in ipairs({ "TradeBarterToggleBtn", "BalanceBtn", "BarterBtn", "TradeButton", "WaresButton", "TradeCloseBtn" }) do
            local fallback = TRADE_LABELS[id]
            if id == "TradeBarterToggleBtn" then
                -- The toggle's caption is both modes' words; say what pressing it does.
                local o = found[id]
                if o and read(o, "IsVisible") ~= false then
                    add({ key = "button/" .. id, stop = "actions", activate = true, enabled = read(o, "IsEnabled") ~= false,
                        label = barter and ui.translate("TradeSwitchToTrade", "Switch to trade") or ui.translate("TradeSwitchToBarter", "Switch to barter") },
                        { control = o })
                end
            else
                control(add, found[id], "button/" .. id, "actions", fallback)
            end
        end
        snapshot.back = found.TradeCloseBtn and "button/TradeCloseBtn" or nil
        snapshot.initialKey = "trader/" .. "empty"
        for _, row in ipairs(snapshot.entries) do
            if row.stop == "trader" then snapshot.initialKey = row.key break end
        end
        return finish(tostring(model) .. tostring(barter))
    end
    P.trade = trade

    -- MakeCamp.xaml (ContextName MakeCamp): the supplies a long rest uses.
    --   SuppliesView        LSListBox, SelectionMode Multiple, ItemsSource
    --                       PartyCampSupplies.Slots (ls:VMCampInventorySlot: Object, SelectedAmount);
    --                       SelectionChanged -> OnItemSelectedCommand(SelectedItems)
    --   SelectedSuppliesAmount / CurrentPlayer.RequiredPartySupplies   "12/40"
    --   AutoSelectBtn       AutoSelectCommand ("Auto-select")
    --   StartRestBtn        ProcessRestCommand ("Long rest" / "Partial rest")
    --   PanelHolder         CancelCampCommand on ToggleInGameMenu (Escape)
    -- Choosing a supply is the list's own selection, toggled on the realized item.
    local LONG_REST, AUTO_SELECT = "h54a9edbag9cf2g4f2egb188g1431d56c3159", "h520e6ffag14aag4d3aga15dg1ed8d9a0b852"
    -- MakeCamp_c, the pad's twin, keeps the x:Name MakeCamp and is told apart by MakeCampHolder
    -- (M.CONTROLLER). The same reader follows it: the game's cursor walks the SuppliesView items
    -- and A toggles one; the total heads the screen and the supplies, and the buttons are prompts.
    local camp = { WIDGETS = { MakeCamp = true }, present = keyboardPage("MakeCamp") }
    function camp.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "camp model unavailable" end
        local follow = twin(root)
        local snapshot, add, finish = builder("MakeCamp", text(LONG_REST) or ui.translate("LongRest", "Long rest"))
        snapshot.stopTitles = { summary = text("h3cef439fg92cdg4b5bgb3fdg5fd5db63d33a") or ui.translate("CampSupplies", "Supplies"),
            supplies = ui.translate("CampSupplyItems", "Supplies to use"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local chosen = number(read(model, "SelectedSuppliesAmount")) or "0"
        local player = read(model, "CurrentPlayer")
        local needed = number(player and read(player, "RequiredPartySupplies"))
        local total = needed and ui.format("CampSuppliesChosen", "Supplies chosen: %s of %s", chosen, needed)
            or ui.format("CampSuppliesChosenOnly", "Supplies chosen: %s", chosen)
        if needed then
            total = total .. ", " .. (tonumber(chosen) >= tonumber(needed)
                and ui.translate("EnoughForALongRest", "enough for a long rest")
                or ui.translate("NotEnoughForALongRest", "not enough for a long rest"))
        end
        if follow then
            snapshot.title = snapshot.title .. ". " .. total
            snapshot.stopTitles.supplies = snapshot.stopTitles.supplies .. ", " .. total
        else
            add({ key = "supplies", label = total, stop = "summary", role = "Text" }, { passive = true, control = root })
        end
        local found = named(root, { SuppliesView = true, AutoSelectBtn = true, StartRestBtn = true })
        local realized, cells = {}, {}
        if found.SuppliesView then
            walk(found.SuppliesView, function(o)
                if class(o):find("ListBoxItem", 1, true) then
                    realized[tostring(read(o, "DataContext"))] = o
                    cells[#cells + 1] = o
                    return true
                end
            end, 4000, 40)
        end
        local n = 0
        for s, slot in ipairs(list(read(model, "PartyCampSupplies"), "Slots")) do
            local item = read(slot, "Object")
            if item then
                n = n + 1
                local label = itemRow(item)
                local container = realized[tostring(slot)]
                local selected = container and read(container, "IsSelected") == true
                local amount = number(read(slot, "SelectedAmount"))
                if selected and amount and amount ~= "0" then
                    label = ui.format("CampSupplyUsing", "%s, using %s", label, amount)
                end
                local key = "supply/" .. tostring(read(item, "EntityUUID") or s)
                if follow then
                    add({ key = key, label = label, stop = "supplies", selected = selected or nil, role = "TickBox" },
                        { passive = true, container = container, model = item })
                else
                add({ key = key, label = label, stop = "supplies", activate = true, selected = selected or nil,
                    role = "TickBox", enabled = container ~= nil },
                    { run = function()
                        if not container or not ui.api then return false end
                        return ui.api().SetControlValue(container, "IsSelected", not (read(container, "IsSelected") == true))
                    end, control = container, findTooltip = container and tipFinder(container) or nil })
                end
            end
        end
        if follow then
            -- An empty cell is a place the game's cursor can stand on.
            for i, cell in ipairs(cells) do
                if not read(read(cell, "DataContext"), "Object") then
                    n = n + 1
                    add({ key = "supply/empty/" .. i, label = ui.translate("LootEmpty", "Empty"), stop = "supplies", role = "Text" },
                        { passive = true, container = cell })
                end
            end
            if n == 0 then return nil, "camp opening" end
            walk(root, function(o)
                if not class(o):find("Button", 1, true) then return end
                local id = read(o, "Name")
                prompt(add, o, "button/" .. tostring(id or read(o, "BoundEvent")), "actions")
                return true
            end, 12000, 96)
            return finish(tostring(model) .. total)
        end
        if n == 0 then
            add({ key = "supplies/empty", label = ui.translate("LootEmpty", "Empty"), stop = "supplies", role = "Text" },
                { passive = true, control = root })
        end
        control(add, found.AutoSelectBtn, "button/AutoSelectBtn", "actions", AUTO_SELECT)
        control(add, found.StartRestBtn, "button/StartRestBtn", "actions", LONG_REST)
        add({ key = "cancel", label = ui.translate("CampCancel", "Cancel"), stop = "actions", activate = true },
            { run = run(model, "CancelCampCommand") })
        snapshot.back = "cancel"
        snapshot.initialKey = found.AutoSelectBtn and "button/AutoSelectBtn" or "supplies"
        return finish(tostring(model))
    end
    P.camp = camp

    -- JournalMap.xaml (x:Name JournalMap, ContextName JournalMap): the map page of the journal.
    --   JournalHeader       MapButton, QuestsButton, InspirationButton, DialoguesButton,
    --                       TutorialsButton (JournalTemplates.xaml), as on the quest page
    --   ZoneName            the region shown
    --   Waypoints           ItemsControl over CurrentPlayer.Waypoints: RegionName, then
    --                       RegionWaypoints over WaypointList (ls:VMWaypoint), each an LSButton
    --                       WaypointEntryButton whose Command is GotoWaypoint(waypoint):
    --                       fast travel, as clicking the waypoint in the sidebar does
    --   TravelError         why travel is refused now (WaypointErrorMessage)
    --   CloseButton         CustomEvent CloseAll
    -- The map picture itself (LSWorldMap) is not read; the scanner and the place list cover it.
    -- JournalMap_c.xaml (x:Name JournalMap_c, the same ContextName) on the pad: no tabs, the
    --   region in SubRegionName, and the waypoints under WaypointContainer only while Y
    --   (WaypointBtn) shows them: each a focusable ContentControl Container holding its name
    --   (txt); A travels there (WaypointListTravelBinding). The prompts sit in the bottom strip.
    local JOURNAL_TABS = {
        { "MapButton", "h7b064d66g5d48g4f9dg93c7g020e32c40def" }, { "QuestsButton", "h70f42b48g6d94g4fadga21egd28627f404d6" },
        { "InspirationButton", "hccf10b5eg7400g48beg8523gb20b5431dd4d" }, { "DialoguesButton", "hc610c4aeg0285g4e2agbc31g4bb458c1c7b3" },
        { "TutorialsButton", "h20907681g950fg42f3g844fg251c11592d4d" } }
    local map = { WIDGETS = { JournalMap = true }, present = function(widget)
        local name = read(widget.object, "Name")
        return name == "JournalMap" or name == "JournalMap_c"
    end }
    function map.inspect(widget)
        local root = widget.object
        local follow = twin(root)
        local snapshot, add, finish = builder("JournalMap", text("h7b064d66g5d48g4f9dg93c7g020e32c40def") or ui.translate("Map", "Map"))
        snapshot.stopTitles = { tabs = ui.translate("Sections", "Sections"), zone = ui.translate("MapZone", "Region"),
            actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local wanted = { ZoneName = true, SubRegionName = true, Waypoints = true, CloseButton = true }
        for _, tab in ipairs(JOURNAL_TABS) do wanted[tab[1]] = true end
        local found = named(root, wanted)
        for _, tab in ipairs(JOURNAL_TABS) do
            local o = found[tab[1]]
            if o then
                local current = tab[1] == "MapButton"
                add({ key = "tab/" .. tab[1], label = text(tab[2]) or words(o)[1] or tab[1], stop = "tabs",
                    selected = current or nil, activate = not current, enabled = read(o, "IsEnabled") ~= false },
                    { control = o })
            end
        end
        local zoneName = found.ZoneName or found.SubRegionName
        local zone = zoneName and words(zoneName)[1]
        if zone then add({ key = "zone", label = zone, stop = "zone", role = "Text" }, { passive = true, control = zoneName }) end
        local count, region, regions = 0, "waypoints", 0
        if found.Waypoints then
            walk(found.Waypoints, function(o)
                local id, kind = read(o, "Name"), class(o)
                if (id == "WaypointEntryButton" and kind:find("Button", 1, true)) or (follow and id == "Container") then
                    local dc = read(o, "DataContext")
                    local label = words(o)[1] or (dc and text(read(dc, "Name")))
                    if label then
                        count = count + 1
                        local enabled = read(o, "IsEnabled") ~= false
                        add({ key = "waypoint/" .. tostring(dc and (read(dc, "Id") or read(dc, "WaypointID")) or label), label = label,
                            stop = region, activate = not follow, enabled = enabled }, { control = o, passive = follow or nil })
                        if not snapshot.initialKey and enabled then snapshot.initialKey = snapshot.entries[#snapshot.entries].key end
                    end
                    return true
                end
                if kind == "TextBlock" then
                    local heading = ui.renderedText(o)
                    if heading and heading ~= "" then
                        regions = regions + 1
                        region = "region/" .. regions
                        snapshot.stopTitles[region] = heading
                    end
                    return true
                end
            end, 12000, 64)
        end
        -- On the pad the list is shut until Y opens it: no list is not no waypoints.
        if count == 0 and (found.Waypoints or not follow) then
            add({ key = "waypoints/none", label = ui.translate("MapNoWaypoints", "No waypoints discovered"), stop = "zone", role = "Text" },
                { passive = true, control = root })
        end
        -- Why the party cannot travel now (in combat, someone too far away, ...).
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local travelError = player and read(player, "TravelError")
        if travelError ~= nil and tostring(travelError) ~= "None" then
            add({ key = "travelError", label = ui.translate("MapTravelBlocked", "Fast travel is not possible now"),
                value = tostring(travelError), stop = "zone", role = "Text" }, { passive = true, control = root })
        end
        if follow then
            walk(root, function(o)
                if class(o):find("Button", 1, true) and read(o, "BoundEvent") ~= nil then
                    prompt(add, o, "button/" .. tostring(read(o, "Name") or read(o, "BoundEvent")))
                    return true
                end
            end, 12000, 64)
        elseif control(add, found.CloseButton, "button/CloseButton", "actions", "h6fefa28bg2149g4cacga071gd95b236b2d0b") then
            snapshot.back = "button/CloseButton"
        end
        if not follow then return finish(tostring(model)) end
        if #snapshot.entries == 0 then return nil, "map opening" end
        local _, bindings = finish(tostring(model))
        -- Opening the waypoints with Y changes rows, not the screen.
        snapshot.context = token("JournalMap") .. token(root) .. token("follow")
        return snapshot, bindings
    end
    P.map = map

    -- RewardPanel.xaml (x:Name RewardPanel): a quest's reward.
    --   QuestName, QuestDescription; MandatoryItems.Slots (what is given anyway);
    --   OptionalItems (choose one: a Border per item whose click runs
    --   ToggleOptionalItemCommand(Object)); ReceiverCharacter.Name;
    --   CloseButton runs GetRewardsAndClose.ActionCommand (take and close).
    -- RewardPanel_c, the pad's twin (the same model), is followed by this reader too: the game's
    -- cursor walks the cells of MandatoryTreasure and OptionalTreasure (a cell's DataContext is
    -- the slot, VMInventorySlot), A chooses (SelectItemButton) and Y accepts
    -- (AcceptSelectionButton, UIEndTurn). The quest heads the screen, the receiver the items given,
    -- and the game's own captions (YouReceive, Choose "0 of 1") head their groups.
    local reward = { WIDGETS = { RewardPanel = true },
        present = function(widget) return read(widget.object, "Name") == "RewardPanel" or twin(widget.object) end, rank = 6 }
    function reward.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "reward model unavailable" end
        local follow = twin(root)
        local snapshot, add, finish = builder("RewardPanel", text(read(model, "QuestName")) or ui.translate("Reward", "Reward"))
        snapshot.stopTitles = { quest = ui.translate("RewardQuest", "Quest"), given = ui.translate("RewardGiven", "You receive"),
            choose = ui.translate("RewardChoose", "Choose one"), actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
        local description = text(read(model, "QuestDescription"))
        local receiver = read(model, "ReceiverCharacter")
        receiver = receiver and text(read(receiver, "Name"))
        local cells, captions = {}, {}
        if follow then
            walk(root, function(o)
                local name = read(o, "Name")
                if name == "YouReceive" or name == "Choose" or name == "CharacterName" then
                    captions[name] = ui.renderedText and ui.renderedText(o) or text(read(o, "Text"))
                    return true
                end
                local item = read(read(o, "DataContext"), "Object")
                if item and not cells[tostring(item)] then cells[tostring(item)] = o; return true end
            end, 12000, 96)
            receiver = receiver or captions.CharacterName
            if description then snapshot.title = snapshot.title .. ". " .. description end
            snapshot.stopTitles.given = captions.YouReceive or snapshot.stopTitles.given
            snapshot.stopTitles.choose = captions.Choose or snapshot.stopTitles.choose
            if receiver then
                snapshot.stopTitles.given = snapshot.stopTitles.given .. ", " .. ui.format("RewardReceiver", "For %s", receiver)
            end
        else
            if description then add({ key = "quest", label = description, stop = "quest", role = "Text" }, { passive = true, control = root }) end
            if receiver then
                add({ key = "receiver", label = ui.format("RewardReceiver", "For %s", receiver), stop = "quest", role = "Text" },
                    { passive = true, control = root })
            end
        end
        for s, slot in ipairs(list(read(model, "MandatoryItems"), "Slots")) do
            local item = read(slot, "Object")
            if item then
                local label, _, details = itemRow(item)
                add({ key = "given/" .. tostring(read(item, "EntityUUID") or s), label = label, stop = "given", role = "Text" },
                    follow and { passive = true, container = cells[tostring(item)], model = item, description = details }
                    or { passive = true, control = root, description = details })
            end
        end
        -- The chosen ones are the model's SelectedItems (CollectionContainsItemBehavior over
        -- SelectedItems, RewardPanel.xaml); each option is an LSButton whose click runs
        -- ToggleOptionalItemCommand(Object), so Enter clicks that button when it is realized.
        local picked = {}
        for _, it in ipairs(list(model, "SelectedItems")) do picked[tostring(it)] = true end
        local optionButtons = {}
        walk(root, function(o)
            if class(o):find("Button", 1, true) then
                local dc = read(o, "DataContext")
                if dc ~= nil then optionButtons[tostring(dc)] = o end
            end
        end, 4000, 48)
        local chosen
        for s, option in ipairs(list(model, "OptionalItems")) do
            local item = read(option, "Object") or option
            local label, _, details = itemRow(item)
            local selected = picked[tostring(item)] == true
            local key = "choose/" .. tostring(read(item, "EntityUUID") or s)
            local button = optionButtons[tostring(option)]
            if follow then
                add({ key = key, label = label, stop = "choose", selected = selected or nil, role = "TickBox" },
                    { passive = true, container = cells[tostring(item)], model = item, description = details })
            else
            add({ key = key, label = label, stop = "choose", activate = true, selected = selected or nil, role = "TickBox" },
                button and { control = button, description = details, findTooltip = tipFinder(button) }
                or { run = run(model, "ToggleOptionalItemCommand", item), description = details })
            end
            if selected then chosen = key end
            snapshot.initialKey = snapshot.initialKey or key
        end
        if follow then
            if #snapshot.entries == 0 then return nil, "rewards opening" end
            walk(root, function(o)
                if not class(o):find("Button", 1, true) then return end
                if read(o, "BoundEvent") ~= nil then
                    prompt(add, o, "button/" .. tostring(read(o, "Name") or read(o, "BoundEvent")), "actions")
                end
                return true
            end, 12000, 96)
            return finish(tostring(model) .. tostring(snapshot.title))
        end
        local found = named(root, { CloseButton = true })
        local accept = found.CloseButton and words(found.CloseButton)[1] or ui.translate("RewardAccept", "Take the reward")
        add({ key = "accept", label = accept, stop = "actions", activate = true },
            found.CloseButton and { control = found.CloseButton } or { run = run(model, "GetRewardsAndClose") })
        snapshot.initialKey = chosen or snapshot.initialKey or "accept"
        return finish(tostring(model))
    end
    P.reward = reward

    -- The pad's party line (PlayerPortraitsActive_c.xaml, x:Name PartyLineActive_c, ContextName
    -- PartyLine; template PreloadedPlayerPortraitsActive_c): LT (PartyManagement) opens it, the
    -- d-pad walks the portraits, A takes the one it is on, B closes. Only a pad page: the
    -- keyboard's portraits are clicked on the HUD. Its resting twin, PartyLine_c, is the HUD and
    -- never claimed. A portrait is an LSEntityObject CharacterCore whose DataContext is the
    -- character (ls:Character): Name, Stats.Health.Value and Max, Stats.IsAlive, DownedInfo.Active,
    -- IsCurrentTurn, ConcentrationSpell, Stats.Level.LevelUpAvailable, CharacterType (Summon,
    -- Follower), PlayerCharacterProperties.IsSelectedForGrouping. The game's focus is that
    -- CharacterCore (probe, 2026-12-03). The model (DCPartyLine) holds the linked groups in
    -- Data.Players[].PartyGroups[].Characters[]; CurrentPlayer.SelectedCharacter is the one in
    -- control. The prompts sit in ButtonHintsLeft, and the game shows which apply where (a
    -- follower links instead of grouping, a camp member is shown instead of taken). The page is
    -- claimed only while a portrait holds the focus: the line closes by leaving the tree, and a
    -- page with no portrait under the cursor is nothing to read.
    local PARTY_HELD = { GroupingPartyButton = true, GroupingAllSplitButton = true }
    local party = { WIDGETS = { PartyLine = true }, rank = 5, present = function(widget)
        if read(widget.object, "Name") ~= "PartyLineActive_c" then return false end
        local focus = read(widget.object, "FocusedElement")
        return focus ~= nil and read(focus, "Name") == "CharacterCore"
    end }
    local function memberLabel(who)
        local parts = { ui.characterName(who) }
        if not parts[1] then return nil end
        local stats = read(who, "Stats")
        local health = stats and read(stats, "Health")
        local hp, max = tonumber(health and read(health, "Value")), tonumber(health and read(health, "Max"))
        local downed = read(who, "DownedInfo")
        if stats and read(stats, "IsAlive") == false then parts[#parts + 1] = ui.translate("PartyDead", "dead")
        elseif (downed and read(downed, "Active") == true) or hp == 0 then
            -- No 0 and no word of ours: the game's own status below names the state, as on the
            -- scanner (2026-12-10).
        elseif hp and max then parts[#parts + 1] = ui.format("CombatHealth", "%s of %s health", number(hp), number(max)) end
        -- Its effects after its health, as the portrait shows their icons (StatusEffects, each an
        -- ls:VMStatus with its Name); the keyboard's R says the same for the steered character.
        for _, status in ipairs(list(who, "StatusEffects")) do
            local name = text(read(status, "Name"))
            if name then parts[#parts + 1] = name end
        end
        local kind = tostring(read(who, "CharacterType") or "")
        if kind:find("Summon", 1, true) then parts[#parts + 1] = ui.translate("PartySummon", "summon")
        elseif kind:find("Follower", 1, true) then parts[#parts + 1] = ui.translate("PartyFollower", "follower") end
        if read(who, "IsCurrentTurn") == true then parts[#parts + 1] = ui.translate("CombatActingNow", "acting now") end
        local spell = read(who, "ConcentrationSpell")
        if spell then
            local name = text(read(spell, "Name"))
            parts[#parts + 1] = ui.translate("CombatConcentration", "concentration") .. (name and ", " .. name or "")
        end
        local level = stats and read(stats, "Level")
        if level and read(level, "LevelUpAvailable") == true then parts[#parts + 1] = ui.translate("LevelUp", "Level up") end
        local properties = read(who, "PlayerCharacterProperties")
        if properties and read(properties, "IsSelectedForGrouping") == true then
            parts[#parts + 1] = ui.translate("PartyChosenForGrouping", "chosen for grouping")
        end
        return table.concat(parts, ", ")
    end
    function party.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        local player = model and read(model, "CurrentPlayer")
        local current = player and read(player, "SelectedCharacter")
        local snapshot, add, finish = builder("PartyLine", ui.translate("Party", "Party"))
        snapshot.stopTitles.actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions")
        -- Which linked group each character is in; a follower or summon is not listed there and
        -- goes with the portrait read before it.
        local groupOf, groups = {}, 0
        for _, owner in ipairs(list(model and read(model, "Data"), "Players")) do
            for _, group in ipairs(list(owner, "PartyGroups")) do
                groups = groups + 1
                for _, who in ipairs(list(group, "Characters")) do groupOf[tostring(who)] = groups end
            end
        end
        local lastGroup, seen = 1, {}
        local ok, failure = pcall(walk, root, function(o)
            local id = read(o, "Name")
            if id == "CharacterCore" then
                local who = read(o, "DataContext")
                local label = who and not seen[tostring(who)] and memberLabel(who)
                if label then
                    seen[tostring(who)] = true
                    lastGroup = groupOf[tostring(who)] or lastGroup
                    local stop = "group/" .. lastGroup
                    if groups > 1 then snapshot.stopTitles[stop] = ui.format("PartyGroup", "linked group %s", lastGroup) end
                    add({ key = "member/" .. tostring(who), label = label, stop = stop,
                        selected = current ~= nil and tostring(who) == tostring(current) or nil },
                        { passive = true, control = o, model = who, tooltipControl = o })
                end
                return true
            end
            if id == "ButtonHintsLeft" then
                pcall(walk, o, function(b)
                    local name = read(b, "Name")
                    if b ~= o and class(b):find("Button", 1, true) then
                        prompt(add, b, "button/" .. tostring(name), "actions", PARTY_HELD[name])
                        return true
                    end
                end, 400, 16)
                return true
            end
        end, 20000, 128)
        -- Past the walk's limit the portraits may be cut short: no screen rather than a part of one.
        if not ok then return nil, "party line not readable: " .. tostring(failure) end
        if #snapshot.entries == 0 then return nil, "party line opening" end
        local _, bindings = finish(tostring(root))
        -- One screen while it is up: a portrait that changes (health, grouping) is said as a row.
        snapshot.context = token("PartyLine") .. token(root) .. token("follow")
        return snapshot, bindings
    end
    P.party = party

    -- Smaller panels read generically, in the order the tree lays them out: their text, their
    -- buttons (the button's own Command), list rows (selected the way a click selects them)
    -- and sliders (moved by their own step). Authored names from each page (Game.pak 2026-11-28):
    --   SplitItem.xaml        Slider TargetCount of ItemCount, ConfirmSplitButton (ApplySplit)
    --   LearnSpells.xaml      ScrollList (multi-select LearnableScrolls: Name, SpellLevel,
    --                         LearnCost), TranscribeButton (TranscribeScrollsCommand), CloseButton
    --   (Pickpocket.xaml is the loot adapter's, with its pad twin: the same item model.)
    --   Examine.xaml          the examined character or item's sheet, CloseExamine
    --   Combine.xaml          the crafting slots and StartActionCommand
    --   TadpolePowersTree.xaml  the illithid powers and their buttons
    --   CharacterFullRespec.xaml  gameplayTabs and finishFullRespec (FinishRespec)
    --   Insert.xaml           the slots an item is put into (SlotsList) beside the bag (Inventory)
    -- Their controller twins (pad) are followed with the same reading: prompts are listed with
    -- their button, a cell drawn as an icon is named by its model, and rows that are not list
    -- items are named in rows (x:Name and the class it must have):
    --   LearnSpells_c.xaml    an ItemsControl ScrollList of LSNineSliceImage Container rows
    --   TadpolePowersTree_c.xaml  Powers, a Grid Container per ls:VMTadpolePower
    --   Combine_c.xaml, Insert_c.xaml  the ingredients or slots and the bag (Inventory), ListBoxes
    --   SortInventory_c.xaml  (Sort_c) the sort orders, an LSListBox whose selection the d-pad moves
    --   ExamineSurfaces_c.xaml  the cloud and surface under the cursor, and Close; no keyboard page
    --   PinnedTooltips_c.xaml  a tooltip the player pinned: R3 on the action radial (UIShowInfo, the
    --                         radial's PinTooltipBinding; Back there too, see the combat adapter),
    --                         Back on other pages (UIPinTooltip). A modal state of its own over
    --                         the page it was pinned on, so it stays when the radial's stick is
    --                         let go. ListBox PinnedTooltips, the selected (last) item the pinned
    --                         tooltip; ChildTooltips, a Grid Container per term it explains, where
    --                         the game's d-pad goes. The tooltip is read in the reader's own lines
    --                         and the d-pad walks them, as a book's paragraphs; the terms are the
    --                         reader's links, so their explanations are not rows of their own.
    --   ModBrowserHome_c, ModBrowserInstalled_c, ModBrowser_c, AccountManagement_c, and the
    --                         splash and mod.io pages, which keep the keyboard's x:Name
    local GENERIC = {
        { name = "SplitItem", title = { "SplitStack", "Split stack" }, rank = 7, pad = "SplitItem_c" },
        { name = "LearnSpells", context = "LearnSpellsContext", title = { "LearnSpells", "Learn spells from scrolls" }, rank = 5,
            pad = "LearnSpells_c", rows = { Container = "NineSlice" } },
        -- Examine_c: the creature's stat rows (named, and the items of four lists, as the game's
        -- focus lands on them, heard live 2026-12-02), or the item card read whole.
        { name = "Examine", title = { "Examine", "Examine" }, rank = 5, pad = "Examine_c",
            subject = { "CurrentPlayer", "UIData", "ExamineTarget", "Name" }, start = "content",
            rows = { PortraitHP = true, ACInfo = true, RaceTypeInfo = true, NPCRaceInfo = true, PlayerRaceInfo = true,
                InitiativeStat = true, MovementStat = true, DarkVisionStat = true, SizeStat = true, weightStat = true,
                ResistanceRow = true, ConditionsListTemplate = true, ItemHealth = true },
            lists = { AbilitiesRow = true, StatusHolder = true, FeaturesHolder = true, SavingThrowRow = true },
            card = "ItemTooltip" },
        { name = "Combine", title = { "Combine", "Combine items" }, rank = 5, pad = "Combine_c" },
        { name = "TadpolePowersTree", title = { "TadpolePowers", "Illithid powers" }, rank = 5,
            pad = "TadpolePowersTree_c", rows = { Container = "Grid" } },
        { name = "Insert", title = { "InsertItem", "Insert an item" }, rank = 5, pad = "Insert_c" },
        { name = "SortInventory", context = "SortInventoryContext", title = { "h6074b15bg8b28g4581gbc17g6f6576c30397", "Sort" },
            rank = 7, pad = "Sort_c" },
        { name = "ExamineSurfaces", context = "ExamineSurfaces_c", title = { "ExamineSurfaces", "Surfaces" }, rank = 5,
            pad = "ExamineSurfaces_c" },
        -- Above every page a tooltip can be pinned on (the radial, examine, the bag).
        { name = "PinnedTooltips_c", title = { "PinnedTooltip", "Pinned tooltip" }, rank = 8,
            pad = "PinnedTooltips_c", skip = { ChildTooltips = true }, documents = true },
        { name = "CharacterFullRespec", title = { "FullRespec", "Full respec" }, rank = 5 },
        -- The in-game mod manager (Mods/ModBrowser/GUI/Pages). Home holds the page tabs; the
        -- page shown beside it lends them, so both are reachable from either page.
        { name = "ModBrowserInstalled", title = { "ModsInstalled", "Installed mods" }, rank = 6, extra = { "ModBrowserHome" },
            pad = "ModBrowserInstalled_c" },
        { name = "ModBrowser", context = "ModBrowserDownload", title = { "ModsBrowse", "Browse mods" }, rank = 6, extra = { "ModBrowserHome" },
            pad = "ModBrowser_c" },
        { name = "ModBrowserHome", title = { "ModManager", "Mod manager" }, rank = 5, pad = "ModBrowserHome_c" },
        { name = "ModBrowserSplashScreen", context = "ModBrowserHome", title = { "ModManager", "Mod manager" }, rank = 7 },
        -- Before a save loads, over the load list (rank 8): a confirmation, Escape is Cancel.
        { name = "ModVerification", title = { "ModVerification", "Mods needed by this save" }, rank = 10,
            modal = true, back = "CancelButton" },
        { name = "ModioSignIn", title = { "ModioSignIn", "Sign in to mod.io" }, rank = 7 },
        { name = "AccountManagement", title = { "AccountManagement", "Accounts" }, rank = 7, pad = "AccountManagement_c" },
        -- The first start (Mods/MainUI/GUI/Pages, Game.pak 2026-12-04): Eula (title, "By
        -- accepting, you agree...", ToSButton and PrivacyButton open the browser, AcceptBtn
        -- goes on to SensitiveSettings, read as an options page), then GammaCalibration (one
        -- Slider bound to Gamma 0.5-1.5, AcceptButton; ResetButtonFirstTimeSetup) or, with an
        -- HDR display, HDRCalibration (two phases of sliders, AcceptButton each). The title
        -- is the page header's own handle; the page starts on the button that goes on.
        { name = "Eula", title = { "hf21c0f1egd4a5g440fgb099gb721c5997f5a", "EULA" }, rank = 7, initial = "button/AcceptBtn" },
        { name = "GammaCalibration", title = { "h9cf496a5gae80g41f4g9e8ag47703135a6a0", "Gamma correction" }, rank = 7,
            slider = "h9cf496a5gae80g41f4g9e8ag47703135a6a0", initial = "button/AcceptButton", pad = "GammaCalibration_c" },
        { name = "HDRCalibration", title = { "h9cf496a5gae80g41f4g9e8ag47703135a6a0", "Gamma correction" }, rank = 7,
            sliderFromText = true, initial = "button/AcceptButton", pad = "HDRCalibration_c" },
    }
    local function genericPanel(spec)
        local panel = { WIDGETS = { [spec.context or spec.name] = true }, rank = spec.rank, present = function(widget)
            local name = read(widget.object, "Name")
            -- A page with no x:Name of its own (HDRCalibration.xaml) is known by its ContextName.
            if name == nil then return widget.name == (spec.context or spec.name) end
            return name == spec.name or (spec.pad ~= nil and name == spec.pad)
        end }
        -- A pad page with no ContextName (SplitItem_c) is named by its x:Name.
        if spec.pad then panel.WIDGETS[spec.pad] = true end
        -- Sibling widgets whose controls this page lends (by x:Name, or its pad twin's), read
        -- before the page.
        local function siblings()
            local out = {}
            if not spec.extra or not ui.api then return out end
            local want = {}
            for _, name in ipairs(spec.extra) do want[name], want[name .. "_c"] = true, true end
            local top = ui.api().GetRoot()
            if top then
                walk(top, function(o)
                    if class(o):match("UIWidget$") then
                        if want[read(o, "Name")] then out[#out + 1] = o end
                        return true
                    end
                end, 512, 16)
            end
            return out
        end
        function panel.inspect(widget)
            local root = widget.object
            -- A page about one thing (Examine: the creature or item) is titled by it, on both devices.
            local subject = read(root, "DataContext")
            -- Its last field is the name: a companion's is a reference only the entity names
            -- (2026-12-04: Gale's Examine said "Examine"), so ui.characterName reads it.
            local fields = spec.subject or {}
            for i = 1, #fields - 1 do subject = subject and read(subject, fields[i]) end
            if #fields > 0 then
                local last = fields[#fields]
                subject = subject and ((last == "Name" and ui.characterName and ui.characterName(subject)) or text(read(subject, last)))
            else subject = nil end
            local snapshot, add, finish = builder(spec.name, subject or ui.translate(spec.title[1], spec.title[2]))
            snapshot.stopTitles = { content = ui.translate("Description", "Description"),
                rows = ui.translate("Choices", "Choices"), actions = ui.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") }
            local follow = twin(root)
            local lastText, closeKey, n, chosenKey, sliderKey = nil, nil, 0, nil, nil
            -- A row that is a tooltip (spec.documents) is a deep card. Its text is under the
            -- card's tooltipContent presenter (DefaultTheme_c.Styles.xaml), deeper than the
            -- reader looks from the row, so the card is read from there, line by line as the
            -- reader opens it (ui.documentLines), and the reader opens it whole with its links,
            -- as the examine card is opened.
            local cards = {}
            local function card(o)
                local key = tostring(o)
                if cards[key] == nil then
                    local found
                    pcall(walk, o, function(c)
                        if found then return true end
                        if read(c, "Name") == "tooltipContent" then found = c; return true end
                    end, 6000, 96)
                    cards[key] = found or o
                end
                return cards[key]
            end
            local firstLine
            local function rowBinding(o)
                if spec.documents then return { passive = true, control = o, documentControl = card(o), document = true } end
                -- The tooltip may hang below the row: Examine_c's feature items are a
                -- ContentPresenter whose ContentControl carries the ManagedTooltip (2026-12-04,
                -- Darkvision on the pad said "No tooltip").
                return { passive = true, control = o, findTooltip = tipFinder(o) }
            end
            local function visit(o)
                if n >= 400 then return true end
                local id, kind = read(o, "Name"), class(o)
                if spec.skip and id and spec.skip[id] then return true end
                -- A twin's card the focus stays on (Examine_c's ItemTooltip): read whole, one row.
                if follow and spec.card and id == spec.card then
                    local parts = words(o, true, 2000)
                    if #parts > 0 then
                        n = n + 1
                        add({ key = "card", label = table.concat(parts, ". "), stop = "rows", speechPosition = false },
                            { passive = true, control = o, documentControl = o, document = true })
                    end
                    return true
                end
                -- A twin's named list whose items are focusable rows (Examine_c's AbilitiesRow): each
                -- item, the first element below the list with a model of its own, is one row.
                if follow and spec.lists and id and spec.lists[id] then
                    local own = tostring(read(o, "DataContext"))
                    pcall(walk, o, function(c)
                        local dc = c ~= o and class(c) == "ContentPresenter" and read(c, "DataContext")
                        if dc ~= nil and dc ~= false and tostring(dc) ~= own then
                            local parts = words(c, true)
                            if #parts > 0 then
                                n = n + 1
                                add({ key = "row/" .. n, label = table.concat(parts, ", "), stop = "rows" }, rowBinding(c))
                            end
                            return true
                        end
                    end, 4000, 32)
                    return true
                end
                -- A twin's focusable row that is no list item: one row, where the game's focus lands.
                -- true takes the named element whatever its class.
                local rowClass = follow and spec.rows and id and spec.rows[id]
                if rowClass and (rowClass == true or kind:find(rowClass, 1, true)) then
                    local parts = words(o, true)
                    local label = #parts > 0 and table.concat(parts, ", ") or modelLabel(read(o, "DataContext"))
                    if label then
                        n = n + 1
                        add({ key = "row/" .. n, label = label, stop = "rows", enabled = read(o, "IsEnabled") ~= false },
                            rowBinding(o))
                    end
                    return true
                end
                -- A pinned card: one row per line, under its own cursor (a pinned card not
                -- chosen is the one before it, dimmed by the game).
                if follow and spec.documents and kind:find("ListBoxItem", 1, true) then
                    if read(o, "IsSelected") == false then return true end
                    for _, line in ipairs(ui.documentLines(card(o))) do
                        n = n + 1
                        local row = add({ key = "line/" .. n, label = line, stop = "card" }, rowBinding(o))
                        firstLine = firstLine or row.key
                    end
                    return true
                end
                if kind:find("ListBoxItem", 1, true) then
                    local parts = words(o, true)
                    -- A row that carries its own button (the installed mods' enable switch) is
                    -- that button, named by the row; otherwise the row is selected as a click
                    -- selects it.
                    -- Only the keyboard page uses it: on a twin it raised at its depth inside a
                    -- deep row (a pinned tooltip's card) and took the whole screen with it.
                    local inner = {}
                    if not follow then
                        walk(o, function(c)
                            if c ~= o and class(c):find("Button", 1, true) then inner[#inner + 1] = c; return true end
                        end, 800, 32)
                    end
                    -- The installed mods' switch is a plain LSButton (modEnableCheckBox) drawing
                    -- an icon from the row's model, so its state is the model's EnabledCurrent
                    -- (ModEnableButtonTemplate, Lib_Keyboard.xaml; read live 2026-11-29).
                    local model = read(o, "DataContext")
                    local enabled = nil
                    if model ~= nil then
                        enabled = read(model, "EnabledCurrent")
                        if enabled == nil then
                            local ok, v = pcall(function() return model.EnabledCurrent end)
                            if ok then enabled = v end
                        end
                    end
                    if follow then
                        -- The game's focus says where the cursor is; a cell drawn as an icon is
                        -- named by its model, and an empty slot is said as empty.
                        local label = #parts > 0 and table.concat(parts, ", ") or modelLabel(model)
                            or (model ~= nil and class(model):find("Slot", 1, true) and ui.translate("LootEmpty", "Empty")) or nil
                        if label then
                            n = n + 1
                            local row = { key = "row/" .. n, label = label, stop = "rows", enabled = read(o, "IsEnabled") ~= false }
                            if type(enabled) == "boolean" then row.value = enabled; row.role = "TickBox" end
                            if read(o, "IsSelected") == true then chosenKey = chosenKey or row.key end
                            add(row, rowBinding(o))
                        end
                    elseif #parts > 0 and #inner > 0 then
                        for i, b in ipairs(inner) do
                            n = n + 1
                            local own = words(b)[1]
                            local row = { key = "row/" .. n, label = i == 1 and table.concat(parts, ", ") or (own or tostring(i)),
                                stop = "rows", activate = true, enabled = read(b, "IsEnabled") ~= false }
                            if i == 1 and own then row.label = row.label .. ", " .. own end
                            if class(b):find("Toggle", 1, true) then row.value = read(b, "IsChecked") == true; row.role = "TickBox" end
                            if i == 1 and type(enabled) == "boolean" then row.value = enabled; row.role = "TickBox" end
                            add(row, { control = b, tooltipControl = o })
                        end
                    elseif #parts > 0 then
                        n = n + 1
                        local selected = read(o, "IsSelected") == true
                        add({ key = "row/" .. n, label = table.concat(parts, ", "), stop = "rows", activate = true,
                            selected = selected or nil, role = "TickBox", enabled = read(o, "IsEnabled") ~= false },
                            { control = o, tooltipControl = o, run = function()
                                if not ui.api then return false end
                                return ui.api().SetControlValue(o, "IsSelected", not (read(o, "IsSelected") == true))
                            end })
                    end
                    return true
                end
                if follow and kind:find("Button", 1, true) and read(o, "BoundEvent") ~= nil then
                    n = n + 1
                    prompt(add, o, "button/" .. (id ~= "" and id or n))
                    return true
                end
                if kind:find("Button", 1, true) or kind:find("CheckBox", 1, true) then
                    local label = words(o)[1]
                    local tip = read(o, "ToolTip")
                    if not label and type(tip) == "string" then label = text(tip) end
                    if not label and (id == "CloseButton" or id == "CloseBtn" or id == "CloseTextBtn" or id == "CloseExamine") then
                        label = text("h6fefa28bg2149g4cacga071gd95b236b2d0b")
                    end
                    if label then
                        n = n + 1
                        local key = "button/" .. (id ~= "" and id or n)
                        local row = { key = key, label = label, stop = "actions", activate = true,
                            enabled = read(o, "IsEnabled") ~= false }
                        if kind:find("Toggle", 1, true) or kind:find("CheckBox", 1, true) then
                            row.value = read(o, "IsChecked") == true; row.role = "TickBox"
                        end
                        row = add(row, { control = o, tooltipControl = o, passive = follow or nil })
                        if id and (id:find("Close", 1, true) or id == spec.back) then closeKey = row.key end
                    end
                    return true
                end
                if kind:match("Slider$") then
                    n = n + 1
                    -- A calibration slider is named by its page (gamma) or by the line above it.
                    local sliderLabel = spec.slider and ui.translate(spec.slider, spec.title[2])
                        or (spec.sliderFromText and lastText) or ui.translate("Amount", "Amount")
                    -- On the pad "5 of 20", where the slider counts whole steps up to a maximum
                    -- (SplitItem_c's TargetCount of ItemCount); the keyboard page shows its own "/20"
                    -- beside the slider. Gamma's 0.5 to 1.5 is no count: its value alone.
                    local step = tonumber(read(o, "SmallChange"))
                    local value, maximum = sliderNumber(read(o, "Value"), step), number(read(o, "Maximum"))
                    if follow and value and maximum and (not step or step >= 1) then value = ui.format("PositionOf", "%s of %s", value, maximum) end
                    local row = add({ key = "slider/" .. (id ~= "" and id or n), label = sliderLabel,
                        value = value, stop = "rows", adjust = not follow, role = "Slider" },
                        follow and { passive = true, control = o } or { control = o, slider = true })
                    sliderKey = sliderKey or row.key
                    return true
                end
                if kind == "TextBlock" then
                    local line = ui.renderedText(o)
                    if line and line ~= "" and line ~= lastText and not line:match("^[%s%p]+$") and line ~= "[ForceUpdate]" then
                        n = n + 1
                        lastText = line
                        add({ key = "text/" .. n, label = line, stop = "content", role = "Text" }, { passive = true, control = o })
                    end
                    return true
                end
            end
            for _, other in ipairs(siblings()) do walk(other, visit, 4000, 64) end
            walk(root, visit, 20000, 96)
            if #snapshot.entries == 0 then return nil, spec.name .. " opening" end
            -- A line of text heads the controls after it ("Search filters", then the filter
            -- switches): it joins their stop, and each heading starts a region there, so
            -- Ctrl+Up/Down jumps from one group to the next. Lines after the last control
            -- stay in the description.
            -- The screen's Close is no group of controls: the lines before it stay content
            -- (2026-12-04: the keyboard's Examine, its whole sheet ahead of Close, became Close's
            -- headings and the cursor could stand on Close alone).
            local entries, nextStop = snapshot.entries, nil
            for i = #entries, 1, -1 do
                local row = entries[i]
                if row.stop == "content" then
                    if nextStop then row.stop = nextStop end
                elseif row.key == closeKey then nextStop = nil
                else nextStop = row.stop end
            end
            local region = {}
            for _, row in ipairs(entries) do
                if row.role == "Text" and row.stop ~= "content" then region[row.stop] = row.key end
                row.region = region[row.stop]
            end
            if follow then
                -- The game's cursor never lands on a line of text. A line heading controls is said
                -- as the cursor moves into them, and the lines before the first control join the
                -- screen's title (SplitItem_c: the item over its slider).
                snapshot.regionTitles = snapshot.regionTitles or {}
                local kept, lead, control = {}, {}, false
                for _, row in ipairs(entries) do
                    if row.role == "Text" and row.stop ~= "content" then
                        snapshot.regionTitles[row.key] = row.label
                        -- A caption repeating the title (Combine_c's "Combine") is not said twice.
                        local said = snapshot.title:lower():find(row.label:lower(), 1, true)
                        if not control and not said then lead[#lead + 1] = row.label end
                    else
                        if row.role ~= "Text" then control = true end
                        kept[#kept + 1] = row
                    end
                end
                if #kept > 0 then
                    snapshot.entries, entries = kept, kept
                    if #lead > 0 then snapshot.title = snapshot.title .. ". " .. table.concat(lead, ". ") end
                end
            end
            snapshot.back = closeKey
            snapshot.modal = spec.modal
            for _, row in ipairs(snapshot.entries) do
                if row.stop == "rows" and row.role ~= "Text" then snapshot.initialKey = row.key break end
            end
            for _, row in ipairs(snapshot.entries) do
                if spec.initial and row.key == spec.initial then snapshot.initialKey = row.key break end
            end
            -- A page never opens on its Close when it holds anything else (2026-12-04: the
            -- keyboard's Examine opened on Close, its sheet in another stop).
            -- A page about one thing opens on what it says (spec.start: Examine's sheet, not the
            -- paperdoll's rotate buttons ahead of it).
            if not snapshot.initialKey and spec.start then
                for _, row in ipairs(snapshot.entries) do
                    if row.stop == spec.start then snapshot.initialKey = row.key break end
                end
            end
            if not snapshot.initialKey then
                for _, row in ipairs(snapshot.entries) do
                    if row.key ~= closeKey then snapshot.initialKey = row.key break end
                end
            end
            if not follow then return finish(tostring(root)) end
            -- The sort list moves its selection, not the focus: with no focus, the selection.
            if chosenKey and read(root, "FocusedElement") == nil then snapshot.focusKey = chosenKey end
            -- A page whose one control is a slider the stick moves (SplitItem_c) holds no focus: the slider.
            if not snapshot.focusKey and sliderKey and read(root, "FocusedElement") == nil then
                snapshot.focusKey, snapshot.focusSource = sliderKey, "Slider"
            end
            -- A pinned card has no cursor in it: the d-pad walks the graph's, from its first line.
            if firstLine then snapshot.focusKey, snapshot.padBrowse = firstLine, "card" end
            local _, bindings = finish(tostring(root))
            -- One screen while it is up: rows that change are said as rows, not as a new screen.
            snapshot.context = token(spec.name) .. token(root) .. token("follow")
            return snapshot, bindings
        end
        return panel
    end
    for _, spec in ipairs(GENERIC) do P[spec.name] = genericPanel(spec) end

    P.ALL = { trade, camp, map, reward, party }
    for _, spec in ipairs(GENERIC) do P.ALL[#P.ALL + 1] = P[spec.name] end
    -- Several pages can share a ContextName (ModBrowserHome); with the widget at hand the one
    -- whose page it is wins.
    function P.find(name, widget)
        local first
        for _, panel in ipairs(P.ALL) do
            if panel.WIDGETS[name] then
                if not widget or not panel.present or panel.present(widget) then return panel end
                first = first or panel
            end
        end
        return first
    end
    return P
end
return M
