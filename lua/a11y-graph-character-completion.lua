-- Naming and the post-confirmation waiting page share the game's footer buttons.
local M = {}
local ACTIONS = { namingToGameplay = true, namingToCompanion = true, CancelReady = true, ExitCC = true }
function M.new(host)
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local function inspect(widget, step)
        local root = widget.object
        local model = read(root, "DataContext")
        local entries, actions, bindings, seen = {}, {}, {}, {}
        local ready, unsupported
        local function words(o)
            local parts = {}
            walk(o, function(child)
                if class(child) == "TextBlock" then
                    local line = host.renderedText(child)
                    if line then parts[#parts + 1] = line end
                    return true
                end
            end, 2048, 32)
            return parts
        end
        local function add(key, label, binding, fields)
            if not label then unsupported = "character completion label not ready"; return end
            local e = fields or {}
            e.key, e.label, e.speechPosition = key, label, false
            e.enabled = read(binding.control, "IsEnabled") ~= false
            bindings[key] = binding
            local destination = e.stop == "actions" and actions or entries
            destination[#destination + 1] = e
        end
        walk(root, function(o)
            local id, kind = read(o, "Name"), class(o)
            if id == "gamePlayPage" or id == "appearancePage" then return true end
            if (step == "Naming" and id == "NamingContent") or (step == "Finish" and id == "readyInfoPage") then
                ready = true
                walk(o, function(child)
                    if read(child, "Name") == "characterName" and class(child):find("TextBox", 1, true) then
                        local valid = read(read(model, "Validity"), "Name") ~= false
                        add("name", text("hfc928d2ega3a9g420egbeb5g0b20ab704959") or host.translate("hfc928d2ega3a9g420egbeb5g0b20ab704959", "Character name"),
                            { control = child }, { value = read(child, "Text"), nativeEdit = true, stop = "choices",
                                reason = not valid and host.translate("InvalidName", "Invalid name") or nil })
                        return true
                    end
                    if class(child) == "TextBlock" then
                        local line = host.renderedText(child)
                        if line and not seen[line] then
                            seen[line] = true
                            add("text/" .. (#entries + 1), line, { passive = true, control = child, document = true },
                                { stop = "description" })
                        end
                        return true
                    end
                end, 4000, 40)
                return true
            end
            if kind:find("Button", 1, true) and ACTIONS[id] then
                local label = words(o)[1]
                if id == "ExitCC" then label = label or text("hb8f17a12gded0g4ed7g8897gfa821f15093c") end
                add("button/" .. id, label, { control = o }, { activate = true, stop = "actions" })
                return true
            end
        end, 12000, 64)
        if not ready or unsupported then return nil, unsupported or "character completion page opening" end
        -- Text editing is a separate Tab zone. Its native cursor keys and Space
        -- pass through; Tab moves to the real Continue/Back controls.
        local ordered = {}
        for _, e in ipairs(entries) do if e.nativeEdit then ordered[#ordered + 1] = e end end
        for _, e in ipairs(entries) do if not e.nativeEdit then ordered[#ordered + 1] = e end end
        for _, e in ipairs(actions) do ordered[#ordered + 1] = e end
        local key = "CharacterCreation/" .. step
        return { key = key, context = key .. ":" .. tostring(root) .. ":" .. tostring(model), entries = ordered,
            title = host.translate("h380aaa99gcf8bg4506gb7a7g547004b51261", "Character creation"), initialKey = bindings.name and "name" or (ordered[1] and ordered[1].key),
            back = bindings["button/CancelReady"] and "button/CancelReady"
                or bindings["button/namingToGameplay"] and "button/namingToGameplay" or nil,
            stopTitles = { choices = host.translate("hfc928d2ega3a9g420egbeb5g0b20ab704959", "Character name"), description = host.translate("Description", "Description"),
                actions = host.translate("h1988a9a5g8b63g4d67gb237ga5ec8f73f748", "Actions") } }, bindings
    end
    -- CharacterCreation_c's namingPage and readyInfoPage hold no focus of their own: the
    -- name box takes it only after A, and the name is typed on the keyboard there as on
    -- PC for everyone (the game has no on-screen keyboard); the first key brings up the
    -- keyboard page, where the recipe above takes over. So the page is said whole when it
    -- opens, like a controller message box.
    local function pad(root, model, page, step, kit)
        local rows = kit.rows()
        local whole = {}
        if step == "Naming" then
            local header, box, missing
            walk(page, function(o)
                local id = read(o, "Name")
                if id == "CharacterNameHeader" then header = host.renderedText(o); return true end
                if id == "characterName" then box = o; return true end
                if id == "MissingRequirementsError" then missing = kit.words(o)[1]; return true end
                if id == "summary" then return true end
            end, 12000, 64)
            local name = text(read(model, "CharacterName")) or text(read(box, "Text"))
            local editable = read(model, "CanEditName") ~= false and read(box, "IsEnabled") ~= false
            local valid = read(read(model, "Validity"), "Name") ~= false
            local label = header or host.translate("hfc928d2ega3a9g420egbeb5g0b20ab704959", "Character name")
            local entry = rows.add("choices", "name", { label = label, value = name,
                reason = not valid and host.translate("InvalidName", "Invalid name") or nil, speechPosition = false },
                { passive = true, control = box or page })
            whole[#whole + 1] = label .. ", " .. (name or host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty"))
            if editable then
                local how = host.translate("TypeWithTheKeyboard", "type with the keyboard")
                rows.add("description", "keyboard", { label = how, speechPosition = false }, { passive = true, control = page })
                whole[#whole + 1] = how
            end
            if entry.reason then whole[#whole + 1] = entry.reason end
            if missing then
                rows.add("description", "missing", { label = missing, speechPosition = false }, { passive = true, control = page })
                whole[#whole + 1] = missing
            end
        else
            walk(page, function(o)
                if class(o) == "TextBlock" then
                    local line = host.renderedText(o)
                    if line then
                        rows.add("description", "text/" .. (#whole + 1), { label = line, speechPosition = false },
                            { passive = true, control = o, document = true })
                        whole[#whole + 1] = line
                    end
                    return true
                end
                if class(o):find("Button", 1, true) then return true end
            end, 4000, 40)
        end
        kit.prompts(page, rows)
        for _, entry in ipairs(rows.entries) do
            if entry.stop == "actions" and entry.enabled ~= false then
                whole[#whole + 1] = entry.value ~= nil and host.format("PadPrompt", "%s, %s", entry.label, tostring(entry.value))
                    or entry.label
            end
        end
        return kit.snapshot(root, model, "CharacterCreation/" .. step, table.concat(whole, ". "), rows, { noGameFocus = true })
    end
    return { inspect = inspect, pad = pad }
end
return M
