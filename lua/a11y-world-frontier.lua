-- Unexplored openings, as a sighted player reads them off the map's fog of war.
--
-- The game's explored layer is the client shroud grid (Ext.Navigation.GetShroud: one byte
-- per cell, 0 shrouded, 255 explored). The grid lives in AI-grid tile units, not metres:
-- a tile is floor(2 * world), so with Scale cells per tile, column = (2x - MinX) * Scale and
-- row = (2z - MinZ) * Scale (row 0 at MinZ). Reversed on bg3_dx11 v4.76.31.656: the server
-- reveal (FUN_1441f55a0) converts a position with FUN_140e4fe00 (floor(2x), floor(2z)) and
-- FUN_1441f4d70 maps a cell back to tile = cell / Scale + 0.5 / Scale + Min.
-- A frontier cell is a shroud cell that
-- is still unexplored, has walkable ground, and touches (8-way) an explored cell with walkable
-- ground at a height the party could step between: ground the party could step onto today
-- and push the fog back. Fog over walls, chasms, sealed pockets or another level's subgrid
-- far above or below is never offered.
-- Touching frontier cells form one opening. Port of the FrontierModel of WrathAccess and
-- WH40KRTAccess onto BG3's grid.
--
-- The whole level is searched, not a radius around the cursor: on the Nautiloid the next
-- unexplored ground was 90 m away while everything nearby was explored, so a radius search
-- answered "nothing" exactly when the player needed to know where to go.
local M = {}
M.EXPLORED = 128   -- the soft edge of the shroud counts as explored from this value
M.SAMPLES = 3      -- walkability probes per cell side (3x3 inside each cell)
M.TILE = 0.5       -- metres per AI-grid tile, the shroud's unit
M.CLIMB = 2.5      -- largest height difference (m) between an opening and the explored ground it touches

local function key(c, r) return c .. ":" .. r end

function M.cellOf(shroud, x, z)
    return math.floor((x / M.TILE - shroud.MinX) * shroud.Scale), math.floor((z / M.TILE - shroud.MinZ) * shroud.Scale)
end

-- Explored state at a world position: true, false, or nil outside the grid / without data.
function M.explored(shroud, x, z)
    if not shroud or not shroud.Scale or shroud.Scale <= 0 or not shroud.Cells then return nil end
    local c, r = M.cellOf(shroud, x, z)
    if c < 0 or r < 0 or c >= shroud.Width or r >= shroud.Height then return nil end
    return shroud.Cells:byte(r * shroud.Width + c + 1) >= M.EXPLORED
end

-- shroud: { Scale, MinX, MinZ, MaxX, MaxZ, Width, Height, Cells }
-- sample(point) -> walkable point or nil (the AI grid at that position and height)
-- height: the height probes are taken at (the cursor's).
-- Returns { { id, cells, points } }: every opening on the level, each with its walkable probes.
function M.openings(shroud, sample, height)
    local scale, w, h, cells = shroud.Scale, shroud.Width, shroud.Height, shroud.Cells
    if not scale or scale <= 0 or not cells or not w or not h or #cells < w * h then return {} end
    local size = M.TILE / scale -- metres per cell
    local function value(c, r)
        if c < 0 or r < 0 or c >= w or r >= h then return nil end
        return cells:byte(r * w + c + 1)
    end
    local walk = {}
    local function ground(c, r)
        local k = key(c, r)
        local known = walk[k]
        if known ~= nil then return known or nil end
        local points = {}
        local x0, z0 = shroud.MinX * M.TILE + c * size, shroud.MinZ * M.TILE + r * size
        for i = 1, M.SAMPLES do
            for j = 1, M.SAMPLES do
                local p = sample({ x0 + (i - 0.5) * size / M.SAMPLES, height, z0 + (j - 0.5) * size / M.SAMPLES })
                if p then points[#points + 1] = p end
            end
        end
        walk[k] = #points > 0 and points or false
        return walk[k] or nil
    end
    -- The probes of a that are within climbing height of some probe of b.
    local function meeting(a, b)
        local out = {}
        for _, p in ipairs(a) do
            for _, q in ipairs(b) do
                if math.abs(p[2] - q[2]) <= M.CLIMB then out[#out + 1] = p; break end
            end
        end
        return out
    end
    -- Only explored cells can border a frontier, so walk those instead of the whole grid.
    local frontier = {}
    for i = 1, w * h do
        -- Run as background work, the walk hands the frame back between rows (M.pace, set by
        -- the host; outside a coroutine it does nothing).
        if i % w == 0 and M.pace then M.pace() end
        if cells:byte(i) >= M.EXPLORED then
            local c, r = (i - 1) % w, (i - 1) // w
            local inside
            for dr = -1, 1 do
                for dc = -1, 1 do
                    local nc, nr = c + dc, r + dr
                    local v = value(nc, nr)
                    local nk = key(nc, nr)
                    if v and v < M.EXPLORED then
                        local outside = ground(nc, nr)
                        if outside then
                            if inside == nil then inside = ground(c, r) or false end
                            -- Only the unexplored ground at a height the explored side reaches:
                            -- a cell over a deck can also hold ground far below it.
                            local points = inside and meeting(outside, inside) or {}
                            if #points > 0 then
                                local cell = frontier[nk]
                                if not cell then cell = { c = nc, r = nr, points = {}, has = {} }; frontier[nk] = cell end
                                for _, p in ipairs(points) do
                                    if not cell.has[p] then cell.has[p] = true; cell.points[#cell.points + 1] = p end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    -- Openings: 8-way flood fill. The id is the first cell in reading order, stable while
    -- the opening stays; keys are all its cells, which outlast the id as the fog recedes.
    local out, seen = {}, {}
    for k, start in pairs(frontier) do
        if M.pace then M.pace() end
        if not seen[k] then
            seen[k] = true
            local stack, members, first, points, keys = { start }, 0, start, {}, {}
            while #stack > 0 do
                local cell = table.remove(stack)
                members = members + 1
                keys[#keys + 1] = key(cell.c, cell.r)
                if cell.r < first.r or (cell.r == first.r and cell.c < first.c) then first = cell end
                for _, p in ipairs(cell.points) do points[#points + 1] = p end
                for dr = -1, 1 do
                    for dc = -1, 1 do
                        local nk = key(cell.c + dc, cell.r + dr)
                        local next = frontier[nk]
                        -- Touching cells join only where their ground is at a reachable height.
                        if next and not seen[nk] and #meeting(next.points, cell.points) > 0 then
                            seen[nk] = true; stack[#stack + 1] = next
                        end
                    end
                end
            end
            out[#out + 1] = { id = "frontier/" .. key(first.c, first.r), cells = members, points = points, keys = keys }
        end
    end
    return out
end

-- Places each opening on its walkable probe nearest the center, the point where the party
-- would step into the unexplored ground. Returns { { id, position, cells, distance } },
-- nearest first, within range.
function M.place(openings, center, range)
    local out = {}
    for _, opening in ipairs(openings) do
        local best, bestD
        for _, p in ipairs(opening.points) do
            local d = math.sqrt((p[1] - center[1]) ^ 2 + (p[2] - center[2]) ^ 2 + (p[3] - center[3]) ^ 2)
            if not bestD or d < bestD then best, bestD = p, d end
        end
        if best and bestD <= range then
            out[#out + 1] = { id = opening.id, position = best, cells = opening.cells, distance = bestD }
        end
    end
    table.sort(out, function(a, b) return a.distance < b.distance end)
    return out
end

function M.compute(shroud, sample, center, range)
    return M.place(M.openings(shroud, sample, center[2]), center, range)
end
return M
