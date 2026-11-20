-- Unexplored openings, as a sighted player reads them off the map's fog of war.
--
-- The game's explored layer is the client shroud grid (Ext.Navigation.GetShroud: one byte
-- per cell, 0 shrouded, 255 explored, row 0 at MaxZ). A frontier cell is a shroud cell that
-- is still unexplored, has walkable ground, and touches (8-way) an explored cell with walkable
-- ground: ground the party could step onto today and push the fog back. Fog over walls,
-- chasms or sealed pockets has no explored walkable neighbour and is never offered.
-- Touching frontier cells form one opening. Port of the FrontierModel of WrathAccess and
-- WH40KRTAccess onto BG3's grid; recomputed on a key press, cached briefly.
local M = {}
M.EXPLORED = 128   -- the soft edge of the shroud counts as explored from this value
M.SAMPLES = 3      -- walkability probes per cell side (3x3 inside each cell)

local function key(c, r) return c .. ":" .. r end

-- shroud: { Scale, MinX, MinZ, MaxX, MaxZ, Width, Height, Cells }
-- sample(point) -> walkable point or nil (the AI grid at that position and height)
-- Returns { { id, position, cells, distance } } nearest first, within range of center.
function M.compute(shroud, sample, center, range)
    local scale, w, h, cells = shroud.Scale, shroud.Width, shroud.Height, shroud.Cells
    if not scale or scale <= 0 or not cells or #cells < w * h then return {} end
    local size = 1 / scale
    local function value(c, r)
        if c < 0 or r < 0 or c >= w or r >= h then return nil end
        return cells:byte(r * w + c + 1)
    end
    local function cellOf(x, z)
        return math.floor((x - shroud.MinX) * scale), math.floor((shroud.MaxZ - z) * scale)
    end
    local reach = math.ceil(range * scale) + 1
    local cc, cr = cellOf(center[1], center[3])
    -- Walkable ground in a cell: the probes that land on the AI grid, at the cursor's height.
    local walk = {}
    local function ground(c, r)
        local k = key(c, r)
        local known = walk[k]
        if known ~= nil then return known or nil end
        local points = {}
        local x0, z1 = shroud.MinX + c * size, shroud.MaxZ - r * size
        for i = 1, M.SAMPLES do
            for j = 1, M.SAMPLES do
                local p = sample({ x0 + (i - 0.5) * size / M.SAMPLES, center[2], z1 - (j - 0.5) * size / M.SAMPLES })
                if p then points[#points + 1] = p end
            end
        end
        walk[k] = #points > 0 and points or false
        return walk[k] or nil
    end
    local frontier = {}
    for r = cr - reach, cr + reach do
        for c = cc - reach, cc + reach do
            local v = value(c, r)
            if v and v < M.EXPLORED and ground(c, r) then
                local edge = false
                for dr = -1, 1 do
                    for dc = -1, 1 do
                        local n = value(c + dc, r + dr)
                        if not edge and (dc ~= 0 or dr ~= 0) and n and n >= M.EXPLORED and ground(c + dc, r + dr) then
                            edge = true
                        end
                    end
                end
                if edge then frontier[key(c, r)] = { c = c, r = r } end
            end
        end
    end
    -- Openings: 8-way flood fill. Each is placed on its walkable probe nearest the
    -- center, the point where the party would step into the unexplored ground. The id
    -- is its first cell in reading order, stable while the opening stays.
    local out, seen = {}, {}
    for k, start in pairs(frontier) do
        if not seen[k] then
            seen[k] = true
            local stack, members, first = { start }, 0, start
            local best, bestD
            while #stack > 0 do
                local cell = table.remove(stack)
                members = members + 1
                if cell.r < first.r or (cell.r == first.r and cell.c < first.c) then first = cell end
                for _, p in ipairs(ground(cell.c, cell.r)) do
                    local d = math.sqrt((p[1] - center[1]) ^ 2 + (p[2] - center[2]) ^ 2 + (p[3] - center[3]) ^ 2)
                    if not bestD or d < bestD then best, bestD = p, d end
                end
                for dr = -1, 1 do
                    for dc = -1, 1 do
                        local nk = key(cell.c + dc, cell.r + dr)
                        if frontier[nk] and not seen[nk] then seen[nk] = true; stack[#stack + 1] = frontier[nk] end
                    end
                end
            end
            if best and bestD <= range then
                out[#out + 1] = { id = "frontier/" .. key(first.c, first.r), position = best, cells = members, distance = bestD }
            end
        end
    end
    table.sort(out, function(a, b) return a.distance < b.distance end)
    return out
end
return M
