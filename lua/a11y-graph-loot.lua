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
local M = {}
M.WIDGETS = { ContainerInventory = true, ContainerWidget = true }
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

    function L.inspect(widget)
        local root = widget.object
        local model = read(root, "DataContext")
        if not model then return nil, "loot model unavailable" end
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
                    local itemName = ui.text(read(item, "Name")) or ui.translate("Item", "item")
                    local count = tonumber(read(item, "Count")) or 1
                    local label = count > 1 and ui.format("LootItemCount", "%s, quantity %s", itemName, count) or itemName
                    if read(item, "IsStolen") == true then label = label .. ", " .. ui.translate("Stolen", "stolen") end
                    local details = {}
                    local description = ui.text(read(item, "Description"))
                    if description and not description:find("%[%d+%]") then details[#details + 1] = description end
                    local gold = number(read(item, "Gold"))
                    if gold then details[#details + 1] = ui.format("LootValue", "Value in gold: %s", gold) end
                    local stats = read(item, "Stats")
                    local weight = stats and read(stats, "Weight")
                    weight = weight and number(read(weight, "Value"))
                    if weight then details[#details + 1] = ui.format("LootWeight", "Weight: %s kg", weight) end
                    local id = read(item, "EntityUUID")
                    local key = "item/" .. c .. "/" .. tostring(id or read(slot, "Index") or s)
                    if bindings[key] then key = key .. "/" .. s end
                    add({ key = key, label = label, stop = stop, activate = true },
                        { command = "TakeItemCommand", owner = model, parameter = item,
                          description = #details > 0 and table.concat(details, ". ") or nil })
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
