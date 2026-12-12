-- Keyboard guardian editor, from CCLib_k.xaml's appearancePageTemplate.
-- All controls and models are resolved afresh within inspect().
local M = {}
local COLLECTIONS = {
    SelectableHeadsListBox = "SelectableHeads", SelectableTopOfHeadListBox = "SelectableTopOfHead",
    SelectableChinsListBox = "SelectableChin", SelectableJawsListBox = "SelectableJaw",
    SelectableScarsListBox = "SelectableScars", SelectableTattoosListBox = "SelectableTattoos",
    SelectableMakeupListBox = "SelectableMakeup", SelectableHairListBox = "SelectableHair",
    SelectableBeardsListBox = "SelectableBeards", SelectableHornsListBox = "SelectableHorns",
    SelectableTailsListBox = "SelectableTail", eyecolourListBox = "SelectableEyeColours",
    SelectableTattooColorsListBox = "SelectableTattooColours", SelectableMakeupColorsListBox = "SelectableMakeupColours",
    SelectableLipTintColorsListBox = "SelectableLipsMakeupColours", SelectableHairColorsListBox = "SelectableHairColours",
    SelectableHairHighlightColorsListBox = "SelectableHighlightColours", SelectableHairGreyingColorsListBox = "SelectableGrayingColours",
    SelectableBeardColorsListBox = "SelectableHairColours", SelectableHornColorsListBox = "SelectableHornColours",
    SelectableHornTipColorsListBox = "SelectableHornTipColours",
    SelectableGenitalsListBox = "SelectableGenitals", scalesList = "SelectableScales",
    SelectablePassiveColorsListBox = "SelectablePassiveColours",
}
local BODY = { femaleBtn = "Female", maleBtn = "Male", femaleStrongBtn = "FemaleStrong", maleStrongBtn = "MaleStrong" }
-- The buttons show only a number over a silhouette; a sighted player sees the figure.
local BODY_LOOKS = {
    Female = "feminine figure, slender and of average height",
    Male = "masculine figure, slender and of average height",
    FemaleStrong = "feminine figure, strong: taller, broader in the shoulders, muscular",
    MaleStrong = "masculine figure, strong: taller, broader in the shoulders, muscular",
}
local ACTIONS = { randomNew = true, randomPrev = true, randomNext = true,
    nextBodyType = true, avatarGameplay = true, ventureForth = true, ExitCC = true,
    HearVoice = true, backToGameplayPage = true, toNamingPage = true }
local ACTION_LABELS = {
    randomPrev = "heff4d9a7g56e6g4000g84c1g6f9ab6e49467", randomNext = "hfbb465c0g5acbg4bf1g9fbagcaf67a9dc6c6",
    ExitCC = "hb8f17a12gded0g4ed7g8897gfa821f15093c",
}
-- Choices the game builds from two buttons around their value, side by side in one Grid
-- (CCLib_k CarouselButtonTemplate), by the name of the previous button: one field the arrows
-- step. The identity takes the header above it; the random look, which has none, the caption
-- the controller layout gives the same carousel (CCLib_c). Read as two buttons, the random
-- look's "Random 3" was never said. Each says its place as the lists do, from the model the
-- game draws it by: the identity's SelectedIdentity among the three the pad lists in this order
-- (CCLib_c IdentityChoice), the random look's RandomAppearanceIndex of RandomAppearanceCount;
-- with no random look made yet the game draws "-" (hb3046cd8), said as empty.
local BUTTON_CAROUSELS = {
    PrevIdentity = { key = "field/identity", next = "NextIdentity", value = "IdentityTxt",
        choices = { "Male", "Female", "Neutral" }, selected = "SelectedIdentity" },
    randomCarouselPrev = { key = "field/randomCarousel", next = "randomCarouselNext", value = "randomCarouselText",
        label = { "h8b63fa05g09d3g445fgb24agcd8718089484", "Random appearance" },
        index = "RandomAppearanceIndex", count = "RandomAppearanceCount" },
}

-- A body type's figure in the player's language (Female, MaleStrong...), as the buttons are said.
function M.bodyLook(host, shape)
    return BODY_LOOKS[shape] and host.translate("Body" .. shape, BODY_LOOKS[shape]) or shape
end

function M.new(host)
    local read, walk, class, text = host.read, host.walk, host.class, host.text
    local function display(v)
        if type(v) == "string" then return text(v) end
        if type(v) == "userdata" or type(v) == "table" then return text(read(v, "Str")) end
    end
    local function modelName(dc)
        return display(read(dc, "Name")) or display(read(dc, "DisplayName")) or display(read(dc, "Text"))
    end
    local function words(root, name)
        local out = {}
        walk(root, function(o)
            if o ~= root and (class(o):find("Button", 1, true) or class(o) == "ListBox") then return true end
            if class(o) == "TextBlock" then
                local s = host.renderedText(o)
                if s and (not name or read(o, "Name") == name) then out[#out + 1] = s end
                return true
            end
        end, 2048, 40)
        return out
    end
    -- A body type button shows only its number over a silhouette: the number and the figure.
    local function bodyLabel(o, id)
        local label = words(o)[1] or text(ACTION_LABELS[id])
        if not BODY[id] then return label end
        local typeLabel = text("hc4f5c05bgc2feg4333ga08fg229b33c42437") or host.translate("hc4f5c05bgc2feg4333ga08fg229b33c42437", "Body type")
        local looks = M.bodyLook(host, BODY[id])
        if host.format then return host.format("BodyTypeDescribed", "%s %s: %s", typeLabel, label or "", looks) end
        return typeLabel .. " " .. (label or "") .. ": " .. looks
    end
    local function inspect(widget)
        local root, model = widget.object, read(widget.object, "DataContext")
        local companion = tostring(read(model, "CharacterCreationStep")) == "Companion"
        if widget.name ~= "CharacterCreation" or tostring(read(root, "Name") or ""):match("_c$") then
            return nil, "guardian editor not active"
        end
        local page, panel, tabList, header, popup, popupConfirm
        local externalActions, externalCarousels = {}, {}
        walk(root, function(o, _, parent)
            local id = read(o, "Name")
            if BUTTON_CAROUSELS[id] then externalCarousels[#externalCarousels + 1] = { o, parent }; return true end
            if id == "gamePlayPage" or id == "Summary" or id == "namingPage" or id == "readyInfoPage" then return true end
            if id == "appearancePage" then page = o end
            if id == "appearancePanel" then panel = o; return true end
            if id == "appearanceTabs" then tabList = o; return true end
            if id == "companionHeader" then header = words(o)[1]; return true end
            if ACTIONS[id] or BODY[id] then externalActions[#externalActions + 1] = o; return true end
        end, 12000, 64)
        if not page or not panel or not tabList then return nil, "guardian editor opening" end
        local tabs, controls, info, actions, bindings = {}, {}, {}, {}, {}
        local choiceModels, siblingLabels = {}, {}
        local activeTab, activeLabel, initial, unsupported = "", nil, nil, nil
        -- Each sub-header the game draws (CCLib_k decoratedHeader: Face, Scarring, Maturity...) opens a
        -- group of its own: said on entering it, its rows counted in it alone, Ctrl+Up/Down between
        -- groups. One flat run of every grid, slider and toggle on a tab was heard 2026-12-11.
        local region, regionCount, regionTitles, regionRows = nil, 0, {}, {}
        local function openRegion(title)
            regionCount = regionCount + 1
            region = "group/" .. regionCount
            regionTitles[region] = title
        end
        local function add(destination, key, label, binding, fields)
            if not label then unsupported = "guardian label not ready: " .. key; return end
            if bindings[key] then error("Duplicate guardian identity: " .. key) end
            local entry = fields or {}; entry.key, entry.label = key, label
            if destination == controls and region then
                entry.region = region
                regionRows[region] = regionRows[region] or {}
                table.insert(regionRows[region], entry)
            end
            entry.stop = destination == tabs and "tabs" or destination == actions and "actions"
                or destination == info and "description" or "choices"
            if destination == info then entry.speechPosition = false end
            if entry.enabled == nil then entry.enabled = read(binding.control, "IsEnabled") ~= false end
            destination[#destination + 1], bindings[key] = entry, binding
            if entry.selected and destination == controls and not initial then initial = key end
            return entry
        end
        -- The chosen item and its place, as a carousel says it (the pad's rows, the identity).
        local function choiceValue(name, index, count)
            if not name then return host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty") end
            return name .. ", " .. host.format("PositionOf", "%s of %s", index, count)
        end
        -- A list the game steps with its own buttons (the voice, the piercing style): its place,
        -- counted by the collection's Count as the colour lists are.
        local function stepValue(list, name)
            local index = tonumber(read(list, "SelectedIndex"))
            local count = tonumber(read(read(list, "ItemsSource"), "Count"))
            if name and index and index >= 0 and count and count > 0 then return choiceValue(name, index + 1, count) end
            return name
        end
        -- A BUTTON_CAROUSELS choice, met at its previous button: its next button and value are
        -- claimed, so the walk does not meet them again as a button and a header.
        local claimed = {}
        local function addButtonCarousel(destination, previous, container, label)
            local spec = BUTTON_CAROUSELS[read(previous, "Name")]
            local nextButton, value
            walk(container, function(child)
                local name = read(child, "Name")
                if name == spec.next then nextButton = child; return true end
                if name == spec.value then value = child; return true end
            end, 256, 24)
            if not nextButton then unsupported = "guardian carousel controls opening: " .. spec.key; return end
            claimed[tostring(nextButton)] = true
            if value then claimed[tostring(value)] = true end
            if spec.label then label = text(spec.label[1]) or host.translate(spec.label[1], spec.label[2]) end
            local shown, dc = value and host.renderedText(value), read(previous, "DataContext")
            local index, count
            if spec.choices then
                local selected = tostring(read(dc, spec.selected))
                for i, choice in ipairs(spec.choices) do if choice == selected then index = i end end
                count = #spec.choices
            else
                index, count = tonumber(read(dc, spec.index)), tonumber(read(dc, spec.count))
                index = index and index + 1
            end
            if count == 0 then shown = choiceValue(nil)
            elseif shown and index and count then shown = choiceValue(shown, index, count) end
            -- The game disables the buttons, not the container (an origin's identity is fixed).
            add(destination, spec.key, label, { control = container, adjustButtons = { previous, nextButton } },
                { value = shown, adjust = true, role = "ComboBox",
                    enabled = read(previous, "IsEnabled") ~= false or read(nextButton, "IsEnabled") ~= false })
        end
        -- A colour button steps its colour with the arrows, as the pad's colour rows do; Enter still
        -- opens the picker and its other settings. The colours are the picker's list, built though
        -- hidden: the one whose selection is the button's colour, each list taken once, in the
        -- order drawn (the left eye's list after the right's when both eyes share a colour).
        -- host.walk skips what is hidden, so the panel is searched through host.children, down to
        -- the lists and not into them.
        local function stepSwatches(found, root)
            if #found == 0 then return end
            local lists, seen, count = {}, {}, 0
            local function search(o, depth)
                if not o or seen[tostring(o)] then return end
                count = count + 1
                if depth > 64 or count > 12000 then error("Guardian colour list scan limit exceeded") end
                seen[tostring(o)] = true
                if class(o) == "ListBox" then
                    if read(o, "SelectedItem") then lists[#lists + 1] = o end
                    return
                end
                for _, child in ipairs(host.children(o)) do search(child, depth + 1) end
            end
            search(root, 0)
            local taken = {}
            for _, swatch in ipairs(found) do
                for _, list in ipairs(lists) do
                    if not taken[tostring(list)] and tostring(read(list, "SelectedItem")) == tostring(swatch.colour) then
                        taken[tostring(list)] = true
                        -- A Noesis collection: counted by its Count, as the pad counts a carousel.
                        local count = tonumber(read(read(list, "ItemsSource"), "Count"))
                        if count then
                            local binding, entry = bindings[swatch.entry.key], swatch.entry
                            binding.choiceList, binding.choiceCount = list, count
                            entry.adjust, entry.role = true, "ComboBox"
                            entry.value = choiceValue(entry.value, (tonumber(read(list, "SelectedIndex")) or 0) + 1, count)
                        end
                        break
                    end
                end
            end
        end
        walk(tabList, function(o)
            if class(o) ~= "ListBoxItem" then return end
            local id, label = read(o, "Name"), words(o, "label")[1] or words(o)[1]
            if not id then unsupported = "guardian tab identity missing"; return true end
            local selected = read(o, "IsSelected") == true
            if selected then activeTab, activeLabel = id, label end
            add(tabs, "tab/" .. id, label, { control = o, selection = true }, { selected = selected, activate = true })
            return true
        end, 2048, 40)
        if activeTab == "" then return nil, "guardian section opening" end
        -- Color pickers are panels inside this widget, not separate UIWidgets.
        -- Their authored Confirm toggles identify the active modal boundary.
        local confirmLabel = text("h5ec59419gbcbag4572gbf24g259ad7f261f2")
        walk(panel, function(o, _, parent)
            if class(o) == "ls.LSToggleButton" and words(o)[1] == confirmLabel and confirmLabel then
                popup, popupConfirm = parent, o
                return true
            end
        end, 8000, 64)
        if popup then tabs = {} end
        local scanRoot, heading, listNumber, fieldNumber = popup or panel, activeLabel, 0, 0
        local swatches = {}
        -- A picker is titled by its own first header, not by whatever text the walk met last
        -- (an intensity slider's caption overwrote it).
        local popupTitle
        local function scanList(list)
            listNumber = listNumber + 1
            local id = read(list, "Name") or ("list" .. listNumber)
            local previous, nextButton, realized, isOptions = nil, nil, {}, false
            walk(list, function(o)
                local name = read(o, "Name")
                if name == "leftBtn" or name == "PreviousComboItem" then previous = o; return true end
                if name == "rightBtn" or name == "NextComboItem" then nextButton = o; return true end
                if class(o) == "ListBoxItem" then
                    local dc = read(o, "DataContext")
                    if read(dc, "ListItemType") then isOptions = true end
                    realized[#realized + 1] = { control = o, model = dc }
                    return true
                end
            end, 6000, 48)
            if isOptions then return false end -- nested real sliders/toggles are handled below
            if popup and not read(list, "Name") and #realized == 0 and not read(list, "SelectedItem") then return true end
            if previous and nextButton then
                add(controls, "field/" .. id, heading, { control = list,
                    adjustButtons = { previous, nextButton } },
                    { value = stepValue(list, words(list, "cTxt")[1] or modelName(read(list, "SelectedItem"))),
                        adjust = true, role = "ComboBox",
                        enabled = read(list, "IsEnabled") ~= false and (read(previous, "IsEnabled") ~= false or read(nextButton, "IsEnabled") ~= false) })
                return true
            end
            local property = COLLECTIONS[id]
            if not property and not read(list, "Name") then
                property = not popup and (activeTab == "raceTab" and "SelectableRaces"
                    or activeTab == "subRaceTab" and "SelectableSubRaces")
                    or (activeTab == "generalTab" and "SelectableSkinColours"
                    or activeTab == "eyesTab" and "SelectableEyeColours")
            end
            local collection = property and read(model, property)
            local count = collection and #collection or #realized
            if count > 1024 then error("Guardian choice limit exceeded") end
            local byModel = {}
            for _, item in ipairs(realized) do byModel[tostring(item.model)] = item.control end
            -- Outside a picker a style list (Face, Scarring, Hairstyle...) is one row the arrows step,
            -- as on the pad and as the identity beside it: each step is the game's own selection.
            -- One row per style ran Scar 1 to Scar 10 down the page (2026-12-11).
            if COLLECTIONS[id] and not popup then
                local items = {}
                for i = 1, count do
                    if collection then items[i] = collection[i] else items[i] = realized[i].model end
                    choiceModels[#choiceModels + 1] = tostring(items[i])
                end
                local index = tonumber(read(list, "SelectedIndex"))
                local chosen = index and items[index + 1]
                local control = chosen and byModel[tostring(chosen)]
                local name = chosen and ((control and words(control, "label")[1]) or modelName(chosen) or (control and words(control)[1]))
                add(controls, "field/" .. id, heading, { control = list, choiceCount = count },
                    { value = choiceValue(name, (index or 0) + 1, count), adjust = true, role = "ComboBox",
                        enabled = read(list, "IsEnabled") ~= false })
                return true
            end
            for i = 1, count do
                -- A model whose row the game has not built yet has no control; it waits (ready = false).
                -- "collection and byModel[...] or realized[i]" fell through to a row past the realized
                -- ones and stopped the whole screen (2026-12-11).
                local dc, control
                if collection then dc = collection[i]; control = byModel[tostring(dc)]
                else dc, control = realized[i].model, realized[i].control end
                local label = control and words(control, "label")[1]
                label = label or modelName(dc) or (control and words(control)[1])
                local identity
                for _, propertyName in ipairs({ "Guid", "Id", "UUID", "Name" }) do
                    local candidate = read(dc, propertyName)
                    if (type(candidate) == "string" and candidate ~= "") or type(candidate) == "number" then
                        identity = candidate; break
                    end
                end
                identity = identity or i
                local key = "choice/" .. id .. "/" .. tostring(identity)
                if bindings[key] then key = key .. "/" .. i end
                choiceModels[#choiceModels + 1] = tostring(dc)
                add(controls, key, label, { control = control, container = control, list = list, model = dc,
                    selection = true, tooltipControl = control }, { activate = true, ready = control ~= nil,
                    enabled = read(list, "IsEnabled") ~= false and read(control, "IsEnabled") ~= false,
                    selected = control and read(control, "IsSelected") == true })
            end
            return true
        end
        walk(scanRoot, function(o, _, parent)
            local kind, id = class(o), read(o, "Name")
            if kind:match("ScrollBar$") then return true end -- FocusControl scrolls the actual fields into view
            if kind:find("TextBox", 1, true) then
                if id ~= "characterName" then unsupported = "unknown appearance text entry"; return true end
                add(controls, "field/name", text("hfc928d2ega3a9g420egbeb5g0b20ab704959") or host.translate("hfc928d2ega3a9g420egbeb5g0b20ab704959", "Character name"),
                    { control = o }, { role = "Edit", nativeEdit = true, value = read(o, "Text"), speechPosition = false })
                return true
            end
            if claimed[tostring(o)] then return true end
            if BUTTON_CAROUSELS[id] then addButtonCarousel(controls, o, parent, heading); return true end
            if kind == "ListBox" then return scanList(o) end
            if kind == "ContentControl" then
                local title = words(o)[1]
                if title then
                    heading = title
                    if popup then popupTitle = popupTitle or title end
                    openRegion(title)
                    return true
                end
            end
            if kind == "TextBlock" then
                local line = host.renderedText(o)
                if line and not siblingLabels[tostring(parent)] then
                    heading = line
                    if activeTab == "raceTab" or activeTab == "subRaceTab" then
                        add(info, "text/" .. (#info + 1), line, { passive = true, control = o, document = true })
                    end
                end
                return true
            end
            if kind == "Slider" then
                fieldNumber = fieldNumber + 1
                local dc = read(o, "DataContext")
                -- Its own value label when the game shows one, else the place between its ends in
                -- percent, as the pad says it: the raw value is a fraction of 1 ("0.35").
                local value, low, high = tonumber(read(o, "Value")), tonumber(read(o, "Minimum")) or 0, tonumber(read(o, "Maximum"))
                local percent = value and high and high > low
                    and host.format("PercentValue", "%s percent", math.floor((value - low) * 100 / (high - low) + 0.5))
                add(controls, "slider/" .. (read(parent, "Name") or fieldNumber), display(read(dc, "Text")) or heading,
                    { control = o, slider = true }, { value = words(o)[1] or percent or value, adjust = true, role = "Slider" })
                return true
            end
            if kind:find("Button", 1, true) then
                if o == popupConfirm then
                    add(actions, "button/confirm", words(o)[1], { control = o }, { activate = true }); return true
                end
                -- The body type row stands first on the page: read there, not after every choice.
                if BODY[id] or id == "nextBodyType" then
                    add(controls, "button/" .. id, bodyLabel(o, id), { control = o }, { activate = true,
                        selected = BODY[id] and tostring(read(model, "BodyTypeAndShape")) == BODY[id] or nil })
                    return true
                end
                if ACTIONS[id] then externalActions[#externalActions + 1] = o; return true end
                -- A colour of the beard's greying (CCLib_k ColorSwatchStyle): its name is only in its tooltip.
                if id == "btn" then
                    local dc = read(o, "DataContext")
                    fieldNumber = fieldNumber + 1
                    add(controls, "choice/swatch/" .. tostring(read(dc, "Id") or read(dc, "Name") or fieldNumber), modelName(dc),
                        { control = o, tooltipControl = o }, { activate = true, selected = read(dc, "IsSelected") == true or nil })
                    return true
                end
                if id and id:match("^swatch") then
                    local entry = add(controls, "field/" .. id, heading, { control = o },
                        { value = words(o)[1] or modelName(read(o, "DataContext")), activate = true })
                    if entry then swatches[#swatches + 1] = { entry = entry, colour = read(o, "DataContext") } end
                    return true
                end
                if id == "heteroChromiaToggle" or id == "ColorOptionTickBoxToggleButton"
                    or id == "displayGenitalsToggle" or id == "linesToggleButton" then
                    local dc = read(o, "DataContext")
                    local value = id == "heteroChromiaToggle" and read(model, "HeterochromiaEnabled")
                    if id == "ColorOptionTickBoxToggleButton" then value = read(dc, "Value") end
                    if id == "displayGenitalsToggle" then value = read(o, "IsChecked") end
                    if id == "linesToggleButton" then
                        value = read(read(model, "AppearancePassive"), "EmptyMaterialSelected") == false
                    end
                    local label = words(o)[1] or display(read(dc, "Text"))
                    if id == "displayGenitalsToggle" or id == "linesToggleButton" then
                        label = words(parent)[1]; siblingLabels[tostring(parent)] = true
                    end
                    if id == "heteroChromiaToggle" then
                        label = words(parent)[1] or text("h6f4a0631g9994g44ffg9468gaec6c6a62838")
                        siblingLabels[tostring(parent)] = true
                    end
                    fieldNumber = fieldNumber + 1
                    add(controls, "toggle/" .. id .. "/" .. fieldNumber, label or heading,
                        { control = o, tooltipControl = id == "heteroChromiaToggle" and parent or o },
                        { value = value, role = "TickBox", activate = true }); return true
                end
                -- A new authored input must not silently disappear from coverage.
                unsupported = "unmapped guardian button: " .. kind .. "/" .. tostring(id); return true
            end
        end, 12000, 64)
        if not popup then
            for _, o in ipairs(externalActions) do
                local id = read(o, "Name")
                local key = "button/" .. id
                if not bindings[key] then
                    add(actions, key, bodyLabel(o, id), { control = o }, { activate = true,
                        selected = BODY[id] and tostring(read(model, "BodyTypeAndShape")) == BODY[id] or nil })
                end
            end
        end
        if not popup then
            for _, found in ipairs(externalCarousels) do addButtonCarousel(actions, found[1], found[2]) end
            stepSwatches(swatches, panel)
        end
        if unsupported then return nil, unsupported end
        if #controls == 0 and #actions == 0 then return nil, "guardian controls opening" end
        for _, list in pairs(regionRows) do
            for i, entry in ipairs(list) do
                if #list > 1 then entry.position = { index = i, count = #list } else entry.speechPosition = false end
            end
        end
        local pageKey = (companion and "Guardian/" or "Appearance/") .. activeTab .. (popup and "/picker" or "")
        local snapshot = { key = pageKey, context = pageKey .. ":" .. tostring(root) .. ":" .. tostring(model)
            .. ":" .. tostring(read(model, "SelectedRace")) .. ":" .. tostring(read(model, "BodyTypeAndShape"))
            .. ":" .. tostring(popup) .. ":" .. table.concat(choiceModels, "|"), entries = {},
            title = popup and (popupTitle or heading) or header or (companion and host.translate("Guardian", "Guardian") or host.translate("h261cce55g1d1eg4c09g9675ge5c1be13e820", "Appearance")),
            regionTitles = regionTitles, modal = popup ~= nil, initialKey = initial or (controls[1] and controls[1].key) or (tabs[1] and tabs[1].key),
            back = popup and "button/confirm" or (bindings["button/avatarGameplay"] and "button/avatarGameplay"
                or bindings["button/backToGameplayPage"] and "button/backToGameplayPage" or nil),
            stopTitles = { tabs = host.translate("Sections", "Sections"), choices = activeLabel or host.translate("Choices", "Choices"),
                description = host.translate("Description", "Description"), actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") } }
        for _, group in ipairs({ tabs, controls, info, actions }) do
            for _, entry in ipairs(group) do snapshot.entries[#snapshot.entries + 1] = entry end
        end
        return snapshot, bindings
    end
    -- CharacterCreation_c: the appearance tab and the guardian page share CCLib_c's
    -- AppearancePanelTemplate. It has no tabs: one list of carousel, slider and toggle rows
    -- under sub-headers, each committed by the game on every press. A on a row with a grid
    -- swaps the list for an icon grid of that row's choices (appearanceSelectedContents).
    -- Returns the grid's title while the grid is up.
    local function pad(panel, rows, ctx, kit)
        local list, grid, subTitle
        walk(panel, function(o)
            local id = read(o, "Name")
            if id == "appearanceList" then list = o; return true end
            if id == "appearanceSelectedContents" then grid = o; return true end
            if id == "subTitleText" then subTitle = host.renderedText(o); return true end
        end, 12000, 64)
        if grid then
            local number = 0
            walk(grid, function(o)
                if class(o) ~= "ListBoxItem" then return end
                number = number + 1
                local dc = read(o, "DataContext")
                local label = words(o, "label")[1] or modelName(dc) or words(o)[1]
                local identity
                for _, propertyName in ipairs({ "Guid", "Id", "UUID", "Name" }) do
                    local candidate = read(dc, propertyName)
                    if (type(candidate) == "string" and candidate ~= "") or type(candidate) == "number" then
                        identity = candidate; break
                    end
                end
                if label then
                    rows.add("choices", "grid/" .. tostring(identity or number), { label = label,
                        selected = read(o, "IsSelected") == true, enabled = read(o, "IsEnabled") ~= false },
                        { passive = true, control = o, container = o, model = dc })
                end
                return true
            end, 8000, 48)
            -- Each icon says its place in the grid.
            local count = 0
            for _, entry in ipairs(rows.entries) do if entry.key:match("^grid/") then count = count + 1 end end
            local index = 0
            for _, entry in ipairs(rows.entries) do
                if entry.key:match("^grid/") then index = index + 1; entry.position = { index = index, count = count } end
            end
            return { title = subTitle or host.translate("h261cce55g1d1eg4c09g9675ge5c1be13e820", "Appearance") }
        end
        if list then kit.scan(list, rows, ctx, true) end
    end
    return { inspect = inspect, pad = pad }
end
return M
