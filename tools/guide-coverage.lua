-- Where the quest helper is blind (2026-11-30): for every journal objective of the game, does
-- the helper have at least one place to point at?
--
-- Sources, as the helper uses them (lua/a11y-world-host.lua h.questRows):
--   marker  the journal's own map markers of the objective (QuestData.obj -> QuestData.mk), drawn
--           by the game on its map while the objective is open;
--   script  an object the story scripts name for a step of this objective (QuestTriggers), not
--           counting "defeat" steps, which the helper never offers (no-spoilers rule).
-- Story items count live only (the server's list), so they are not counted here.
--
-- The act of a quest comes from the levels its markers stand on; a quest with no marker takes
-- the act most quests of its journal section have, then of its id prefix. Levels by act (the level
-- names in QuestData.mk): TUT_Avernus_C is the prologue
-- (counted with Act 1), WLD_Main_A and CRE_Main_A Act 1, SCL_Main_A and INT_Main_A Act 2,
-- BGO_Main_A, CTY_Main_A, IRN_Main_A, END_Main and EPI_Main_A Act 3.
--
-- Run: tools/guide-coverage.ps1 (it builds the runner and the English text file). By hand:
--   build/native/tests/lua-check.exe tools/guide-coverage.lua <root> <english.xml> <out.md> [<ign list>]
local M = {}

M.LEVEL_ACT = { TUT_Avernus_C = 1, WLD_Main_A = 1, CRE_Main_A = 1, SCL_Main_A = 2, INT_Main_A = 2,
    BGO_Main_A = 3, CTY_Main_A = 3, IRN_Main_A = 3, END_Main = 3, EPI_Main_A = 3 }

local function hidden(category) return type(category) == "string" and category:find("HiddenBoosters", 1, true) ~= nil end

-- The English text of the handles we need, from the game's english.xml (convert-loca output).
function M.readTexts(path, wanted)
    local texts = {}
    local fh = path and io.open(path, "rb")
    if not fh then return texts end
    for line in fh:lines() do
        local handle, body = line:match('contentuid="([^"]+)"[^>]*>(.-)</content>')
        if handle and wanted[handle] then
            body = body:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&")
            body = body:gsub("<[^>]->", "")
            texts[handle] = body
        end
    end
    fh:close()
    return texts
end

function M.wantedHandles(qd, pd)
    local wanted = {}
    for _, q in pairs(qd.q or {}) do if q[1] then wanted[q[1]] = true end end
    for _, o in pairs(qd.obj or {}) do if o[2] then wanted[o[2]] = true end end
    for _, c in pairs(qd.cat or {}) do if c[2] then wanted[c[2]] = true end end
    for _, h in pairs(pd and pd.lvl or {}) do wanted[h] = true end
    return wanted
end

local function majority(counts)
    local best, bestCount, total = nil, 0, 0
    for k, c in pairs(counts) do
        total = total + c
        if c > bestCount or (c == bestCount and best and k < best) then best, bestCount = k, c end
    end
    if best and bestCount * 10 >= total * 7 then return best end
    return nil
end

--- qd: QuestData; qt: QuestTriggers; texts: handle -> English text (may be empty).
function M.analyze(qd, qt, texts)
    texts = texts or {}
    local function text(handle) return handle and texts[handle] or nil end
    -- Objectives of each quest, and each step's objective.
    local objectivesOf, stepObjective = {}, {}
    for oid, o in pairs(qd.obj or {}) do
        local qid = o[1]
        if qid and o[2] and not oid:find("_COMPLETION$") then
            objectivesOf[qid] = objectivesOf[qid] or {}
            local markers, levels = {}, {}
            for i = 3, #o do
                local list = qd.mk and qd.mk[o[i]]
                if list then
                    markers[#markers + 1] = o[i]
                    for _, m in ipairs(list) do if m[1] then levels[m[1]] = true end end
                end
            end
            objectivesOf[qid][#objectivesOf[qid] + 1] = { id = oid, handle = o[2], markers = markers, levels = levels,
                scripts = 0, defeatOnly = 0 }
        end
    end
    for qid, steps in pairs(qd.steps or {}) do
        stepObjective[qid] = {}
        for _, s in ipairs(steps) do stepObjective[qid][s[1]] = s[3] end
    end
    -- Script objects per objective (defeat steps are never offered).
    local byObjective = {}
    for _, list in pairs(qt and qt.t or {}) do
        for _, t in ipairs(list) do
            local oid = stepObjective[t[1]] and stepObjective[t[1]][t[2]]
            if oid then
                byObjective[oid] = byObjective[oid] or { scripts = 0, defeat = 0 }
                if t[3] == "defeat" then byObjective[oid].defeat = byObjective[oid].defeat + 1
                else byObjective[oid].scripts = byObjective[oid].scripts + 1 end
            end
        end
    end
    -- Act of each quest: its markers' levels, else its section's, else its prefix's.
    local quests, actOf = {}, {}
    local bySection, byPrefix = {}, {}
    for qid, q in pairs(qd.q or {}) do
        local act
        for _, o in ipairs(objectivesOf[qid] or {}) do
            for level in pairs(o.levels) do
                local a = M.LEVEL_ACT[level]
                if a and (not act or a < act) then act = a end
            end
        end
        actOf[qid] = act
        if act then
            local section, prefix = q[2] or "?", qid:match("^([^_]+)_") or qid
            bySection[section] = bySection[section] or {}; bySection[section][act] = (bySection[section][act] or 0) + 1
            byPrefix[prefix] = byPrefix[prefix] or {}; byPrefix[prefix][act] = (byPrefix[prefix][act] or 0) + 1
        end
    end
    for qid, q in pairs(qd.q or {}) do
        local act, how = actOf[qid], "markers"
        if not act then
            act, how = bySection[q[2] or "?"] and majority(bySection[q[2] or "?"]), "section"
            if not act then act, how = byPrefix[qid:match("^([^_]+)_") or qid] and majority(byPrefix[qid:match("^([^_]+)_") or qid]), "prefix" end
            if not act then how = "unknown" end
        end
        local section = q[2] or "?"
        local cat = qd.cat and qd.cat[section]
        local entry = { id = qid, title = text(q[1]) or qid, section = section, sectionName = cat and text(cat[2]) or section,
            priority = cat and cat[1] or 0, act = act, actFrom = how, hidden = hidden(section), objectives = {} }
        for _, o in ipairs(objectivesOf[qid] or {}) do
            local s = byObjective[o.id]
            o.scripts = s and s.scripts or 0
            o.defeatOnly = s and s.defeat or 0
            o.text = text(o.handle) or o.id
            o.source = (#o.markers > 0 and o.scripts > 0) and "both" or #o.markers > 0 and "marker"
                or o.scripts > 0 and "script" or "none"
            local levelList = {}
            for level in pairs(o.levels) do levelList[#levelList + 1] = level end
            table.sort(levelList)
            o.levelList = levelList
            entry.objectives[#entry.objectives + 1] = o
        end
        table.sort(entry.objectives, function(a, b) return a.id < b.id end)
        quests[#quests + 1] = entry
    end
    table.sort(quests, function(a, b)
        if (a.section == "MainQuest") ~= (b.section == "MainQuest") then return a.section == "MainQuest" end
        if a.priority ~= b.priority then return a.priority > b.priority end
        if a.sectionName ~= b.sectionName then return a.sectionName < b.sectionName end
        return a.title < b.title
    end)
    -- Totals per act (hidden quests are not in the journal and are left out).
    local acts = {}
    for _, q in ipairs(quests) do
        if not q.hidden then
            local key = q.act or 0
            local a = acts[key] or { objectives = 0, covered = 0, marker = 0, script = 0, both = 0, none = 0, quests = 0 }
            acts[key] = a
            a.quests = a.quests + 1
            for _, o in ipairs(q.objectives) do
                a.objectives = a.objectives + 1
                a[o.source] = a[o.source] + 1
                if o.source ~= "none" then a.covered = a.covered + 1 end
            end
        end
    end
    return { quests = quests, acts = acts }
end

local function normal(title)
    title = (title or ""):lower()
    title = title:gsub("\226\128\153", "'"):gsub("\195\168", "e"):gsub("\195\187", "u") -- ’ è û
    title = title:gsub("[^%w ]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    return title
end

--- ign: list of { area, title }. Matches IGN's titles to the game's quest titles.
function M.compare(result, ign)
    local byTitle = {}
    for _, q in ipairs(result.quests) do
        local key = normal(q.title)
        byTitle[key] = byTitle[key] or {}
        table.insert(byTitle[key], q)
    end
    -- A guide often words a title its own way ("Rescuing the Druid Halsin" for the journal's
    -- "Rescue the Druid Halsin"): the closest title by shared words counts as a near match.
    local STOP = { the = true, to = true, a = true, an = true, of = true, from = true, ["for"] = true, about = true }
    local function words(title)
        local set, n = {}, 0
        for word in normal(title):gmatch("%S+") do
            -- A rough stem, enough for "rescuing" and "rescue", "towers" and "tower".
            word = word:gsub("s$", ""):gsub("ing$", ""):gsub("e$", "")
            if not STOP[word] and not set[word] then set[word] = true; n = n + 1 end
        end
        return set, n
    end
    local function closest(title)
        local want, wn = words(title)
        local best, bestScore
        for _, q in ipairs(result.quests) do
            if not q.hidden then
                local have, hn = words(q.title)
                local shared = 0
                for word in pairs(want) do if have[word] then shared = shared + 1 end end
                local score = shared / math.max(wn, hn, 1)
                if score >= 0.6 and (not bestScore or score > bestScore) then best, bestScore = q, score end
            end
        end
        return best
    end
    local matched, missing, used = {}, {}, {}
    for _, row in ipairs(ign or {}) do
        local list = byTitle[normal(row.title)]
        local alias = not list and row.journal and byTitle[normal(row.journal)]
        if list or alias then
            for _, q in ipairs(list or alias) do used[q.id] = true end
            matched[#matched + 1] = { ign = row, quests = list or alias, alias = alias and true or nil }
        else
            local near = closest(row.title)
            if near then
                used[near.id] = true
                matched[#matched + 1] = { ign = row, quests = { near }, near = true }
            else missing[#missing + 1] = row end
        end
    end
    local extra = {}
    for _, q in ipairs(result.quests) do
        if q.act == 1 and not q.hidden and not used[q.id] then extra[#extra + 1] = q end
    end
    return { matched = matched, missing = missing, extra = extra }
end

function M.readIgn(path)
    local rows = {}
    local fh = path and io.open(path, "rb")
    if not fh then return nil end
    for line in fh:lines() do
        line = line:gsub("\r$", "")
        if line ~= "" and not line:find("^#") then
            local area, title, journal = line:match("^(.-)|([^|]+)|(.+)$")
            if not area then area, title = line:match("^(.-)|(.+)$") end
            if area then rows[#rows + 1] = { area = area, title = title, journal = journal } end
        end
    end
    fh:close()
    return rows
end

local function pct(n, total) if total == 0 then return "-" end return string.format("%d%%", math.floor(n * 100 / total + 0.5)) end

function M.render(result, comparison, stamp)
    local out = {}
    local function w(s) out[#out + 1] = s end
    w("# Quest helper coverage")
    w("")
    w("For Claude only: this report names every quest and objective of the game. Do not read it to the player.")
    w("")
    w("Made " .. (stamp or "") .. " by tools/guide-coverage.ps1. An objective is covered when the helper has at least one")
    w("target for it: the journal's own map marker, or an object the story scripts name for one of its steps")
    w("(not \"defeat\" steps, which the helper never offers). Story items are found live and are not counted.")
    w("Quests in the hidden \"booster\" sections are not in the journal and are left out.")
    w("")
    w("## Coverage by act")
    w("")
    local total = { objectives = 0, covered = 0 }
    for _, act in ipairs({ 1, 2, 3, 0 }) do
        local a = result.acts[act]
        if a then
            total.objectives = total.objectives + a.objectives; total.covered = total.covered + a.covered
            w(string.format("- %s: %d quests, %d objectives, covered %d (%s): marker only %d, script only %d, both %d; no source %d",
                act == 0 and "Act unknown" or ("Act " .. act), a.quests, a.objectives, a.covered, pct(a.covered, a.objectives),
                a.marker, a.script, a.both, a.none))
        end
    end
    w(string.format("- All acts: %d objectives, covered %d (%s)", total.objectives, total.covered, pct(total.covered, total.objectives)))
    for _, act in ipairs({ 1, 2, 3, 0 }) do
        w("")
        w("## " .. (act == 0 and "Act unknown" or ("Act " .. act)) .. ": objectives with no source")
        local section
        local any = false
        for _, q in ipairs(result.quests) do
            if (q.act or 0) == act and not q.hidden then
                local blind = {}
                for _, o in ipairs(q.objectives) do if o.source == "none" then blind[#blind + 1] = o end end
                if #blind > 0 or act == 1 then
                    if section ~= q.sectionName then section = q.sectionName; w(""); w("### " .. section); w("") end
                    any = true
                    local covered = #q.objectives - #blind
                    w(string.format("- %s (%s): %d of %d objectives covered%s", q.title, q.id, covered, #q.objectives,
                        q.actFrom ~= "markers" and (", act from " .. q.actFrom) or ""))
                    for _, o in ipairs(blind) do
                        w("  - " .. o.text .. " (" .. o.id .. (o.defeatOnly > 0 and ", defeat steps only" or "") .. ")")
                    end
                end
            end
        end
        if not any then w(""); w("None.") end
    end
    if comparison then
        w("")
        w("## Act 1 against IGN's walkthrough")
        w("")
        w("Quest titles from tools/data/ign-act1.txt, matched to the game's English quest titles.")
        w("")
        w("Found in the mod's data:")
        w("")
        for _, m in ipairs(comparison.matched) do
            local parts = {}
            for _, q in ipairs(m.quests) do
                local a = result.acts[q.act or 0]
                local covered, n = 0, #q.objectives
                for _, o in ipairs(q.objectives) do if o.source ~= "none" then covered = covered + 1 end end
                parts[#parts + 1] = string.format("%s, act %s, %d of %d objectives covered", q.id,
                    q.act and tostring(q.act) or "unknown (no marker; spans acts)", covered, n)
            end
            w("- " .. m.ign.area .. ": " .. m.ign.title .. (m.near and (" ~ " .. m.quests[1].title .. " (close title)")
                or m.alias and (" = " .. m.quests[1].title .. " (journal title, IGN words it its own way)") or "")
                .. " -> " .. table.concat(parts, "; "))
        end
        w("")
        w("In IGN's list but not found by title in the mod's data:")
        w("")
        if #comparison.missing == 0 then w("None.") end
        for _, row in ipairs(comparison.missing) do
            w("- " .. row.area .. ": " .. row.title .. " (IGN's own page title; no journal quest has this or a close title)")
        end
        w("")
        w("Act 1 quests in the mod's data that IGN's list does not name (side and minor quests, or another title):")
        w("")
        if #comparison.extra == 0 then w("None.") end
        for _, q in ipairs(comparison.extra) do w("- " .. q.sectionName .. ": " .. q.title .. " (" .. q.id .. ")") end
    end
    w("")
    return table.concat(out, "\n")
end

local root, textsPath, outPath, ignPath = ...
if root and outPath then
    local qd = dofile(root .. "/lua/a11y-questdata.lua")
    local qt = dofile(root .. "/lua/a11y-questtriggers.lua")
    local okPd, pd = pcall(dofile, root .. "/lua/a11y-placedata.lua")
    local texts = M.readTexts(textsPath, M.wantedHandles(qd, okPd and pd or nil))
    local result = M.analyze(qd, qt, texts)
    local ign = ignPath and M.readIgn(ignPath)
    local comparison = ign and M.compare(result, ign)
    local text = M.render(result, comparison, os.date("%Y-%m-%d %H:%M"))
    local fh = assert(io.open(outPath, "wb"))
    fh:write(text); fh:close()
    local a1 = result.acts[1] or { objectives = 0, covered = 0 }
    print(string.format("guide coverage: act 1 %d of %d objectives (%s); report %s", a1.covered, a1.objectives,
        pct(a1.covered, a1.objectives), outPath))
    if comparison then print(string.format("ign: %d matched, %d missing, %d extra", #comparison.matched, #comparison.missing, #comparison.extra)) end
end
return M
