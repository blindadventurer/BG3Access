-- Tooltip documents and their graph reader. No engine objects or global state.
-- Sources supply text and references { id, label, target }; target is resolved
-- by the host on follow, never a cached game object or eagerly rendered page.
local M = {}

function M.clean(raw)
    if type(raw) ~= "string" then return nil end
    local text = raw:gsub("<[Bb][Rr]%s*/?>", "\n"):gsub("</[Pp]%s*>", "\n")
        :gsub("<[^>]*>", ""):gsub("&nbsp;", " "):gsub("&lt;", "<")
        :gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&")
        :gsub("[ \t\r]+", " "):gsub(" *\n *", "\n"):gsub("^%s+", ""):gsub("%s+$", "")
    return text ~= "" and text or nil
end

-- Keep references on the paragraph containing their anchor, with a trailing
-- list only for references whose label cannot be attached. Do not globally
-- deduplicate spoken text: identical values on different rows are meaningful.
-- M.links, when the host sets it, mines raw markup (<LSTag> glossary terms) for
-- references the host can open; rendered text has no markup and gains none.
---@type (fun(raw: string): table[])|nil
M.links = nil

function M.page(title, blocks, extras)
    local page = { title = M.clean(title), lines = {}, refs = {} }
    local claimed = {}
    for _, block in ipairs(blocks or {}) do
        local text = M.clean(block.text)
        local lines = {}
        for line in (text or ""):gmatch("[^\n]+") do
            lines[#lines + 1] = { text = line, refs = {} }
        end
        local blockRefs = block.refs or {}
        local mined = M.links and type(block.text) == "string" and M.links(block.text) or nil
        if mined and #mined > 0 then
            blockRefs = { table.unpack(blockRefs) }
            for _, ref in ipairs(mined) do blockRefs[#blockRefs + 1] = ref end
        end
        local localSeen = {}
        for _, ref in ipairs(blockRefs) do
            local id = ref.id or ref
            if ref.label and ref.target and not localSeen[id] then
                localSeen[id], claimed[id] = true, true
                local destination
                for _, line in ipairs(lines) do
                    if line.text:find(ref.label, 1, true) then destination = line.refs; break end
                end
                destination = destination or (#lines == 1 and lines[1].refs) or page.refs
                destination[#destination + 1] = ref
            end
        end
        for _, line in ipairs(lines) do page.lines[#page.lines + 1] = line end
    end
    -- RTAccess's fallback for a single unbroken paragraph. Authored multiline
    -- text keeps its boundaries; an otherwise unwalkable paragraph splits at
    -- sentence punctuation, with each reference kept on its first matching line.
    if #page.lines == 1 then
        local only, split = page.lines[1], {}
        for line in only.text:gsub("([.!?]) +", "%1\n"):gmatch("[^\n]+") do
            split[#split + 1] = { text = line, refs = {} }
        end
        if #split > 1 then
            for _, ref in ipairs(only.refs) do
                local destination = page.refs
                for _, line in ipairs(split) do
                    if line.text:find(ref.label, 1, true) then destination = line.refs; break end
                end
                destination[#destination + 1] = ref
            end
            page.lines = split
        end
    end
    for _, ref in ipairs(extras or {}) do
        local id = ref.id or ref
        if ref.label and ref.target and not claimed[id] then
            claimed[id] = true; page.refs[#page.refs + 1] = ref
        end
    end
    if #page.lines == 0 and #page.refs == 0 then return nil end
    return page
end

function M.reader(K, host)
    local r = { stack = {} }
    local pending
    local function time() return host.time and host.time() or 0 end
    local function top() return r.stack[#r.stack] end
    local function noTooltip() host.speak(host.translate("NoTooltip", "No tooltip"), true) end
    local follow
    local function render(frame)
        local b = K.newBuilder(frame.state)
        b:beginStop("tooltip")
        for i, line in ipairs(frame.page.lines) do
            local refs = line.refs
            b:add("line/" .. i, { announcements = { K.part(line.text, "label") },
                onTooltip = function() follow(refs) end,
                onActivate = #refs > 0 and function() follow(refs) end or nil })
        end
        if #frame.page.refs > 0 then
            b:pushContext(host.translate("References", "References"), host.translate("List", "list"))
            for i, ref in ipairs(frame.page.refs) do
                b:add("ref/" .. i, { announcements = { K.part(ref.label, "label") },
                    onTooltip = function() follow({ ref }) end,
                    onActivate = function() follow({ ref }) end })
            end
            b:popContext()
        end
        return b:build()
    end
    local function announce(frame, from, title)
        local key = frame.state.curKey and frame.state.curKey.key
        local line = key and K.compose(frame.graph.render, from, key)
        if line then host.speak(title and title .. ". " .. line or line, true) end
    end
    function r.push(page)
        if not page or (#page.lines == 0 and #page.refs == 0) then noTooltip(); return false end
        if #r.stack >= 32 then host.speak(host.translate("TooltipDepthLimitReached", "Tooltip depth limit reached"), true); return false end
        local frame = { page = page, state = K.newState() }
        frame.graph = K.newGraph(function() return render(frame) end, frame.state)
        if not frame.graph:rerender() or not frame.graph:current() then noTooltip(); return false end
        r.stack[#r.stack + 1] = frame
        announce(frame, nil, page.title)
        return true
    end
    local function open(target, deadline)
        local ok, page, reason = pcall(host.open, target)
        if not ok and host.log then host.log(page) end
        if ok and reason == "pending" and time() < (deadline or time() + 1000) then
            pending = { target = target, frame = top(), deadline = deadline or time() + 1000, retry = time() + 100 }
            return
        end
        pending = nil
        r.push(ok and page or nil)
    end
    follow = function(refs)
        if not refs or #refs == 0 then noTooltip()
        elseif #refs == 1 then
            open(refs[1].target)
        else r.push({ title = host.translate("References", "References"), lines = {}, refs = refs }) end
    end
    function r.key(key)
        local frame = top()
        if not frame then return false end
        pending = nil -- moving/back cancels a delayed child from the old line
        local before = frame.state.curKey.key
        if key == "ESCAPE" then
            table.remove(r.stack)
            if top() then announce(top()) end
        elseif key == "UP" or key == "DOWN" then
            frame.graph:move(key == "UP" and "up" or "down")
        elseif key == "HOME" or key == "END" then
            frame.graph:moveToEdge(key == "HOME" and "up" or "down")
        elseif key == "SPACE" then frame.graph:tooltip()
        elseif key == "RETURN" or key == "KP_ENTER" then frame.graph:activate() end
        if top() == frame and frame.state.curKey.key ~= before then announce(frame, before) end
        return true
    end
    function r.depth() return #r.stack end
    function r.tick()
        if pending and pending.frame == top() and time() >= pending.retry then
            open(pending.target, pending.deadline)
        end
    end
    function r.focus() local frame = top(); return frame and frame.state.curKey.key end
    function r.clear() r.stack = {}; pending = nil end
    return r
end

return M
