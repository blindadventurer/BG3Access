-- Targeted Noesis reads for tooltip documents. All UI objects are local to a
-- call; references contain checked paths and identities, never userdata.
local M = {}

-- TextBlockFormatter uses a sentinel Text value while its formatted/localized
-- sentence lives in Inlines. Keep that sentence intact, including run spacing.
function M.renderedText(ui, root)
    local seen, count = {}, 0
    local function collect(object, depth)
        if not object or seen[tostring(object)] then return nil end
        if depth > 32 or count >= 2048 then error("Formatted text limit exceeded") end
        seen[tostring(object)], count = true, count + 1
        if ui.visible and not ui.visible(object) then return nil end
        if tostring(object.Type or ""):match("LineBreak$") then return "\n" end
        local raw = ui.text(ui.read(object, "Text"))
        if raw and not raw:match("^%s*%[ForceUpdate%]%s*$") then return raw end
        local inlines = ui.read(object, "Inlines")
        if not inlines then return nil end
        if #inlines > 2048 then error("Formatted inline limit exceeded") end
        local parts = {}
        for i = 1, #inlines do
            local part = collect(inlines[i], depth + 1)
            if part then parts[#parts + 1] = part end
        end
        return #parts > 0 and table.concat(parts) or nil
    end
    return collect(root, 0)
end

function M.new(ui, pages)
    local read, text, visible = ui.read, ui.text, ui.visible
    local S = {}
    local function authored(value)
        local raw = text(value)
        return raw and not raw:find("%[%d+%]") and raw or nil
    end
    local function descendants(object)
        local out, seen = {}, {}
        for _, child in ipairs(ui.children(object)) do
            seen[tostring(child)] = true
            out[#out + 1] = { object = child, field = "children", index = #out + 1 }
        end
        local inlines = read(object, "Inlines")
        if inlines then
            if #inlines > 2048 then error("Tooltip inline limit exceeded") end
            for i = 1, #inlines do
                local child = inlines[i]
                if not seen[tostring(child)] then
                    seen[tostring(child)] = true
                    out[#out + 1] = { object = child, field = "Inlines", index = i }
                end
            end
        end
        return out
    end
    local function extend(path, edge)
        local out = {}
        for i, part in ipairs(path) do out[i] = part end
        out[#out + 1] = { field = edge.field, index = edge.index, id = tostring(edge.object) }
        return out
    end
    local function anchor(object, seen, depth)
        if depth > 12 or seen[tostring(object)] then return nil end
        seen.count = (seen.count or 0) + 1
        if seen.count > 200 then return nil end
        seen[tostring(object)] = true
        local direct = M.renderedText(ui, object) or text(read(object, "Content"))
        if direct then return pages.clean(direct) end
        local named = ui.label and ui.label(object)
        if named then return pages.clean(named) end
        local parts = {}
        for _, edge in ipairs(descendants(object)) do
            local word = anchor(edge.object, seen, depth + 1)
            if word then parts[#parts + 1] = word end
        end
        if #parts > 0 then return table.concat(parts, " ") end
        return nil
    end
    local function associatedTip(object)
        local tip = read(object, "ToolTip")
        if not tip or type(tip) == "string" then return tip end
        local owner = read(tip, "Inline") or read(tip, "PlacementTarget")
        if owner and tostring(owner) ~= tostring(object) then
            -- The pad builds a spell button's card itself when its cursor lands, placed on something
            -- else but bound to the button's data (2026-12-03, tooltip-watch-1..3). That card is this
            -- row's, open and whole; taken over, it closed and lost its data. Not so when it hangs
            -- on another row carrying the same shared card.
            local data = read(tip, "DataContext")
            local boundHere = data ~= nil and tostring(data) == tostring(read(object, "DataContext"))
            local otherRow = tostring(read(owner, "ToolTip")) == tostring(tip)
            if not (boundHere and not otherRow and read(tip, "IsOpen") == true) then return nil end
        end
        -- ManagedTooltip resources are shared. Only their current owner may
        -- read a generated card. An authored string needs no owner context.
        if not authored(read(tip, "Content")) and (not owner or read(tip, "IsOpen") ~= true) then return nil end
        return tip
    end
    function S.capture(root, title, prefix, keepTitle)
        local blocks, seen, count = {}, {}, 0
        local function refsUnder(object, path, refs, scanned, depth)
            if depth > 32 or scanned[tostring(object)] then return end
            scanned[tostring(object)] = true
            count = count + 1
            if count > 3000 then error("Tooltip scan limit exceeded") end
            if not visible(object) then return end
            local tag, tagType = read(object, "TagTooltip"), read(object, "TagType")
            tagType = tagType ~= nil and tostring(tagType):match("([%w_]+)$") or nil
            local tip = read(object, "ToolTip")
            if type(tag) == "string" and tag ~= "" and ui.glossary and ui.glossary(tag, tagType) then
                -- A rule term reads from the game's own handles; no popup to wait for.
                local label = anchor(object, {}, 0)
                if label then
                    refs[#refs + 1] = { id = "tag:" .. (tagType or "") .. ":" .. tag, label = label,
                        target = { glossary = true, tag = tag, tagType = tagType, label = label } }
                end
            elseif tip ~= nil then
                local label = anchor(object, {}, 0)
                if label then
                    refs[#refs + 1] = { id = tostring(object), label = label,
                        target = { path = path, id = tostring(object), label = label,
                            tag = read(object, "TagTooltip"), tagType = read(object, "TagType") } }
                end
            end
            for _, edge in ipairs(descendants(object)) do
                refsUnder(edge.object, extend(path, edge), refs, scanned, depth + 1)
            end
        end
        local function collect(object, path, depth)
            if depth > 40 or seen[tostring(object)] then return end
            seen[tostring(object)] = true
            count = count + 1
            if count > 3000 then error("Tooltip scan limit exceeded") end
            if not visible(object) then return end
            -- The pad template's picture of the pin button ("Untersuchen") above a pinnable card
            -- (DefaultTheme_c, 2026-12-03): a prompt, not part of what the card says.
            if read(object, "Name") == "uiHintContainer" then return end
            local raw = M.renderedText(ui, object)
            if raw and raw:match("^[%s%p]+$") then return end -- visual list separators
            if raw and pages.clean(raw) then
                local refs = {}
                refsUnder(object, path, refs, {}, 0)
                blocks[#blocks + 1] = { text = raw, refs = refs }
                return -- TextBlock and its Runs describe the same sentence.
            end
            for _, edge in ipairs(descendants(object)) do collect(edge.object, extend(path, edge), depth + 1) end
        end
        collect(root, prefix or {}, 0)
        if not keepTitle and #blocks > 1 and pages.clean(blocks[1].text) == pages.clean(title) and #blocks[1].refs == 0 then
            table.remove(blocks, 1)
        end
        return pages.page(title, blocks)
    end
    local function resolve(root, target)
        local object = root
        if not visible(object) then return nil end
        for _, part in ipairs(target.path or {}) do
            if part.field == "ToolTip" then object = associatedTip(object)
            else
                local list = part.field == "children" and ui.children(object) or read(object, part.field)
                object = list and list[part.index]
            end
            if not object or type(object) == "string" or tostring(object) ~= part.id or not visible(object) then return nil end
        end
        if tostring(object) ~= target.id or read(object, "TagTooltip") ~= target.tag
            or read(object, "TagType") ~= target.tagType or anchor(object, {}, 0) ~= target.label then return nil end
        return object
    end
    function S.follow(root, target)
        local object = resolve(root, target)
        if not object then return nil end
        local tip = associatedTip(object)
        if type(tip) == "string" then return pages.page(target.label, { { text = authored(tip) } }) end
        if not tip then
            local candidate = read(object, "ToolTip")
            if candidate and ui.openTooltip and ui.openTooltip(object, candidate) then
                if ui.opened then ui.opened(target, tostring(candidate)) end
                return nil, "pending" -- let Noesis bind and lay out the requested card
            end
            return nil
        end
        local path = extend(target.path or {}, { object = tip, field = "ToolTip" })
        -- Prefer the rendered card, preserving its inline references. Static
        -- string content remains readable before a popup is materialized.
        local page = S.capture(tip, target.label, path)
        if page then return page end
        page = pages.page(target.label, { { text = authored(read(tip, "Content")) } })
        if page then return page end
        -- The game hides an open card it has nothing for, by its own binding: the level-up's
        -- empty spell slot (CCSpellRefTooltip, collapsed while Spell is null, 2026-12-03). Bound
        -- to this row's data already and empty, it will not fill by waiting; bound to another, it
        -- may. Hidden alone is not empty: the game holds a hotbar card collapsed while it builds
        -- it, with the action as its Content (2026-12-03, keyboard: Jump said "No tooltip").
        local visibility = read(tip, "Visibility")
        local data = read(tip, "DataContext")
        if (visibility == "Collapsed" or visibility == "Hidden") and data ~= nil and read(tip, "Content") == nil
            and tostring(data) == tostring(read(object, "DataContext")) then
            return nil, "hidden by the game"
        end
        if ui.openTooltip then return nil, "pending" end
    end
    function S.control(root, title)
        return S.follow(root, { id = tostring(root), path = {}, label = anchor(root, {}, 0),
            tag = read(root, "TagTooltip"), tagType = read(root, "TagType") })
    end
    function S.close(root, target, tipId)
        local object = resolve(root, target)
        if not object then return end
        local tip = read(object, "ToolTip")
        if tip and type(tip) ~= "string" and tostring(tip) == tipId then
            local owner = read(tip, "Inline") or read(tip, "PlacementTarget")
            if tostring(owner) == tostring(object) and ui.closeTooltip then ui.closeTooltip(tip) end
        end
    end
    return S
end

return M
