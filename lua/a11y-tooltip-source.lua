-- Targeted Noesis reads for tooltip documents. All UI objects are local to a
-- call; references contain checked paths and identities, never userdata.
local M = {}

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
        local direct = text(read(object, "Text")) or text(read(object, "Content"))
        if direct then return pages.clean(direct) end
        local parts = {}
        for _, edge in ipairs(descendants(object)) do
            local word = anchor(edge.object, seen, depth + 1)
            if word then parts[#parts + 1] = word end
        end
        return #parts > 0 and table.concat(parts, " ") or nil
    end
    local function associatedTip(object)
        local tip = read(object, "ToolTip")
        if not tip or type(tip) == "string" then return tip end
        local owner = read(tip, "Inline") or read(tip, "PlacementTarget")
        if owner and tostring(owner) ~= tostring(object) then return nil end
        -- ManagedTooltip resources are shared. Only their current owner may
        -- read a generated card. An authored string needs no owner context.
        if not authored(read(tip, "Content")) and (not owner or read(tip, "IsOpen") ~= true) then return nil end
        return tip
    end
    function S.capture(root, title, prefix)
        local blocks, seen, count = {}, {}, 0
        local function refsUnder(object, path, refs, scanned, depth)
            if depth > 32 or scanned[tostring(object)] then return end
            scanned[tostring(object)] = true
            count = count + 1
            if count > 3000 then error("Tooltip scan limit exceeded") end
            if not visible(object) then return end
            local tip = read(object, "ToolTip")
            if tip ~= nil then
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
            local raw = text(read(object, "Text"))
            if raw and pages.clean(raw) then
                local refs = {}
                refsUnder(object, path, refs, {}, 0)
                blocks[#blocks + 1] = { text = raw, refs = refs }
                return -- TextBlock and its Runs describe the same sentence.
            end
            for _, edge in ipairs(descendants(object)) do collect(edge.object, extend(path, edge), depth + 1) end
        end
        collect(root, prefix or {}, 0)
        if blocks[1] and pages.clean(blocks[1].text) == pages.clean(title) and #blocks[1].refs == 0 then
            table.remove(blocks, 1)
        end
        return pages.page(title, blocks)
    end
    function S.follow(root, target)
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
        local tip = associatedTip(object)
        if type(tip) == "string" then return pages.page(target.label, { { text = authored(tip) } }) end
        if not tip then return nil end
        local path = extend(target.path or {}, { object = tip, field = "ToolTip" })
        -- Prefer the rendered card, preserving its inline references. Static
        -- string content remains readable before a popup is materialized.
        local page = S.capture(tip, target.label, path)
        if page then return page end
        return pages.page(target.label, { { text = authored(read(tip, "Content")) } })
    end
    function S.control(root, title)
        return S.follow(root, { id = tostring(root), path = {}, label = anchor(root, {}, 0),
            tag = read(root, "TagTooltip"), tagType = read(root, "TagType") })
    end
    return S
end

return M
