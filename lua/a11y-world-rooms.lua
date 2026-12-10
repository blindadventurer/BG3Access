-- Room segmentation over a walkable raster: which room a point is in, and the openings
-- (exits) between rooms.
--
-- Lua port of WH40KRTAccess's Access.Core RoomSegmenter (itself descended from
-- WrathAccess's RoomMap watershed). Pure arithmetic: the host samples the game's AI grid
-- into a raster and this module never touches the engine.
--
-- Pipeline: symmetrised connectivity -> connected components -> furniture islands ->
-- chamfer 3-4 clearance -> slope mask -> persistence watershed as a level-by-level flood ->
-- merge regions joined by anything wider than a doorway -> merge undersized regions ->
-- boundary edges, grouped into openings.
--
-- Rules carried over from the original:
-- 1. Every adjacency goes through the connectivity mask; a pair the party cannot step
--    across never joins a room and never makes an exit.
-- 2. The watershed over-proposes; merging decides whether what joins two spaces is a
--    narrow gap cut through a wall (a doorway) or the space carrying on.
-- 3. A region with no connected neighbour is kept rather than dropped.
--
-- Thresholds are in metres here and converted to cells, since BG3's raster is the 0.5 m
-- AI tile (WrathAccess 0.25 m, RT 1.35 m).
local M = {}

-- k: 1=S 2=N 3=W 4=E 5=SW 6=SE 7=NW 8=NE (z grows north, x grows east)
local DZ = { -1, 1, 0, 0, -1, -1, 1, 1 }
local DX = { 0, 0, -1, 1, -1, 1, -1, 1 }
local OPP = { 2, 1, 4, 3, 8, 7, 6, 5 }
local NORTH, EAST = 2, 4
M.DZ, M.DX = DZ, DX

M.PERSIST = 0.7          -- m of clearance both basins must rise above their saddle to be proposed apart
M.MAX_OPENING = 5.0      -- m: the widest contiguous gap that is still a doorway (Nautiloid passages are 4-5 m)
M.CONSTRICTION = 0.6     -- a doorway is narrower than this share of the wider space it joins
M.FURNITURE_AREA = 6     -- m^2: interior unwalkable islands up to this cast no clearance shadow
M.MIN_ROOM_AREA = 12     -- m^2
M.MIN_STAIR_AREA = 2.5   -- m^2
M.SLOPE = 0.5            -- rise/run above which a cell is sloped (0.35 read the Nautiloid's organic floor as stairs)
M.STAIR_RISE = 1.5       -- m a sloped region must climb to count as stairs

-- Long builds run inside a coroutine and hand control back to the game when their slice of
-- time is spent; outside a coroutine this does nothing. A step is weighed by its work: a loop
-- that paces once a row passes the row's width. The host sets M.yield, its own pace for the
-- background work, which hands the frame back once the frame's shared budget is spent; it is
-- asked every 200 weighed steps, so the clock is not read at every cell. A count of 3000 steps
-- per slice made slices of 63 ms on average and up to 12 s: the loops that pace once per row
-- of a 520-cell raster ran it whole, 270,000 ground samples, between two yields (2026-12-07,
-- every rebuild while exploring). Without the host the count stands, as in the offline tests.
-- Every loop over the raster or a list as long paces, whatever it does: a slice is only as
-- short as the longest stretch between two paces. Stretches left without one (the furniture
-- and small-room merges, the mask morphs, the watershed's ordering and seeding, filling and
-- relabelling tables) ran the slices to 146 ms on a 520-cell raster offline, and 0.2 to 2 s
-- in game (2026-12-08: 79.6 ms on average over 2549 slow ticks).
local ops = 0
local function pace(weight)
    ops = ops + (weight or 1)
    if ops < (M.yield and 200 or 3000) then return end
    ops = 0
    if M.yield then M.yield(); return end
    if coroutine.isyieldable() then coroutine.yield() end
end
M.pace = pace

local function bit(mask, k) return (mask >> (k - 1)) & 1 == 1 end

local function find(parent, a)
    while parent[a] ~= a do parent[a] = parent[parent[a]]; a = parent[a] end
    return a
end

local function pairKey(a, b) if a < b then return a .. ":" .. b end return b .. ":" .. a end

-- Neighbour index of cell i (0-based) in direction k, or nil off the grid.
local function step(i, k, w, d)
    local gz, gx = i // w + DZ[k], i % w + DX[k]
    if gz < 0 or gx < 0 or gz >= d or gx >= w then return nil end
    return gz * w + gx
end

local function components(walk, link, w, n)
    local parent = {}
    for i = 0, n - 1 do parent[i] = i; if i % w == 0 then pace(w) end end
    for i = 0, n - 1 do
        pace()
        if walk[i] then
            for k = 1, 8 do
                if bit(link[i], k) then
                    local j = (i // w + DZ[k]) * w + (i % w + DX[k])
                    local a, b = find(parent, i), find(parent, j)
                    if a ~= b then parent[a] = b end
                end
            end
        end
    end
    local comp = {}
    for i = 0, n - 1 do comp[i] = walk[i] and find(parent, i) or -1; if i % w == 0 then pace(w) end end
    return comp
end

-- Small interior unwalkable islands (crates, consoles, pillars): no clearance shadow, and a
-- bridge for the watershed only on proof that the floor around them is one component.
local function furniture(walk, comp, w, d, maxCells)
    local n = w * d
    local noShadow, bridge, visited = {}, {}, {}
    for i = 0, n - 1 do
        if i % w == 0 then pace(w) end
        if not walk[i] and not visited[i] then
            local blob, stack, cells, border = {}, { i }, 0, false
            visited[i] = true
            while #stack > 0 do
                local j = table.remove(stack)
                cells = cells + 1
                pace()
                if cells <= maxCells then blob[#blob + 1] = j end
                local gz, gx = j // w, j % w
                if gz == 0 or gx == 0 or gz == d - 1 or gx == w - 1 then border = true end
                for k = 1, 8 do
                    local m = step(j, k, w, d)
                    if m and not walk[m] and not visited[m] then visited[m] = true; stack[#stack + 1] = m end
                end
            end
            if not border and cells <= maxCells then
                for _, j in ipairs(blob) do noShadow[j] = true end
                local ring, one = nil, true
                for _, j in ipairs(blob) do
                    pace()
                    for k = 1, 8 do
                        local m = step(j, k, w, d)
                        if m and walk[m] then
                            if ring == nil then ring = comp[m] elseif comp[m] ~= ring then one = false end
                        end
                    end
                    if not one then break end
                end
                if one and ring then for _, j in ipairs(blob) do bridge[j] = true end end
            end
        end
    end
    return noShadow, bridge
end

local function clearance(walk, noShadow, w, d, cell)
    local n, INF = w * d, math.maxinteger // 4
    local dist = {}
    for i = 0, n - 1 do dist[i] = (walk[i] or noShadow[i]) and INF or 0; if i % w == 0 then pace(w) end end
    for gz = 0, d - 1 do
        pace(w)
        for gx = 0, w - 1 do
            local i = gz * w + gx
            if dist[i] ~= 0 then
                local best = dist[i]
                if gx > 0 then best = math.min(best, dist[i - 1] + 3) end
                if gz > 0 then
                    best = math.min(best, dist[i - w] + 3)
                    if gx > 0 then best = math.min(best, dist[i - w - 1] + 4) end
                    if gx < w - 1 then best = math.min(best, dist[i - w + 1] + 4) end
                end
                dist[i] = best
            end
        end
    end
    for gz = d - 1, 0, -1 do
        pace(w)
        for gx = w - 1, 0, -1 do
            local i = gz * w + gx
            if dist[i] ~= 0 then
                local best = dist[i]
                if gx < w - 1 then best = math.min(best, dist[i + 1] + 3) end
                if gz < d - 1 then
                    best = math.min(best, dist[i + w] + 3)
                    if gx < w - 1 then best = math.min(best, dist[i + w + 1] + 4) end
                    if gx > 0 then best = math.min(best, dist[i + w - 1] + 4) end
                end
                dist[i] = best
            end
        end
    end
    -- A grid with no wall at all has unbounded clearance everywhere.
    local clear = {}
    for i = 0, n - 1 do
        clear[i] = dist[i] >= INF and math.huge or dist[i] * cell / 3; if dist[i] >= INF then dist[i] = INF end
        if i % w == 0 then pace(w) end
    end
    return clear, dist, INF
end

local function morph(m, w, d, n, dilate)
    local src = {}
    for i = 0, n - 1 do src[i] = m[i]; if i % w == 0 then pace(w) end end
    for i = 0, n - 1 do
        local gz, gx = i // w, i % w
        if gx == 0 then pace(w) end
        local l, r, s, u = gx > 0 and src[i - 1], gx < w - 1 and src[i + 1], gz > 0 and src[i - w], gz < d - 1 and src[i + w]
        if dilate then m[i] = src[i] or l or r or s or u or false
        else m[i] = src[i] and (gx == 0 or l) and (gx == w - 1 or r) and (gz == 0 or s) and (gz == d - 1 or u) or false end
    end
end

local function slope(walk, link, y, w, d, cell)
    local n, sloped = w * d, {}
    for i = 0, n - 1 do
        if i % w == 0 then pace(w) end
        local dy = 0
        if walk[i] then
            for k = 1, 4 do
                if bit(link[i], k) then
                    local j = (i // w + DZ[k]) * w + (i % w + DX[k])
                    dy = math.max(dy, math.abs(y[i] - y[j]))
                end
            end
        end
        sloped[i] = walk[i] and dy / cell > M.SLOPE or false
    end
    morph(sloped, w, d, n, true); morph(sloped, w, d, n, false)
    for i = 0, n - 1 do sloped[i] = sloped[i] and walk[i] or false; if i % w == 0 then pace(w) end end
    morph(sloped, w, d, n, false); morph(sloped, w, d, n, true)
    for i = 0, n - 1 do sloped[i] = sloped[i] and walk[i] or false; if i % w == 0 then pace(w) end end
    return sloped
end

-- Crossable cardinal edges where two labels meet, optionally grouped by label pair.
local function boundaries(label, link, w, d, into, byPair)
    for z = 0, d - 1 do
        pace(w)
        for x = 0, w - 1 do
            local i = z * w + x
            local la = label[i]
            if la >= 0 then
                for _, e in ipairs({ { x + 1 < w and EAST, i + 1 }, { z + 1 < d and NORTH, i + w } }) do
                    local k, j = e[1], e[2]
                    if k and bit(link[i], k) then
                        local lb = label[j]
                        if lb >= 0 and lb ~= la then
                            local edge = { a = la, b = lb, i = i, j = j }
                            if into then into[#into + 1] = edge end
                            if byPair then
                                local key = pairKey(la, lb)
                                byPair[key] = byPair[key] or {}
                                table.insert(byPair[key], edge)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Contiguous runs (8-way) among a pair's boundary cells: each run is one opening.
local function runs(edges, w, d)
    local cells, byCell = {}, {}
    for _, e in ipairs(edges) do
        pace()
        if not byCell[e.i] then byCell[e.i] = {}; cells[#cells + 1] = e.i end
        table.insert(byCell[e.i], e)
    end
    local seen, out = {}, {}
    for _, start in ipairs(cells) do
        if not seen[start] then
            seen[start] = true
            local stack, run = { start }, {}
            while #stack > 0 do
                local c = table.remove(stack)
                pace()
                for _, e in ipairs(byCell[c]) do run[#run + 1] = e end
                for k = 1, 8 do
                    local m = step(c, k, w, d)
                    if m and byCell[m] and not seen[m] then seen[m] = true; stack[#stack + 1] = m end
                end
            end
            out[#out + 1] = run
        end
    end
    return out
end

local function widest(edges, w, d)
    local best = 0
    for _, run in ipairs(runs(edges, w, d)) do
        local cells = {}
        local count = 0
        for _, e in ipairs(run) do if not cells[e.i] then cells[e.i] = true; count = count + 1 end end
        pace(#run)
        best = math.max(best, count)
    end
    return best
end

local function mergeWide(label, link, sloped, regions, w, d, maxOpening, clear, cell, y)
    if regions <= 1 then return false end
    for _ = 1, 16 do
        local edges, walls, size, slopedN, reach, low, high = {}, {}, {}, {}, {}, {}, {}
        for i = 0, w * d - 1 do
            local la = label[i]
            if i % w == 0 then pace(w) end
            if la >= 0 then
                size[la] = (size[la] or 0) + 1
                reach[la] = math.max(reach[la] or 0, math.min(clear[i], 20))
                low[la] = math.min(low[la] or math.huge, y[i]); high[la] = math.max(high[la] or -math.huge, y[i])
                if sloped[i] then slopedN[la] = (slopedN[la] or 0) + 1 end
                local gz, gx = i // w, i % w
                for _, k in ipairs({ EAST, NORTH }) do
                    local fz, fx = gz + 2 * DZ[k], gx + 2 * DX[k]
                    if fz >= 0 and fx >= 0 and fz < d and fx < w then
                        local mid = (gz + DZ[k]) * w + (gx + DX[k])
                        local lb = label[fz * w + fx]
                        if lb >= 0 and lb ~= la and not (bit(link[i], k) and bit(link[mid], k)) then
                            local key = pairKey(la, lb)
                            walls[key] = (walls[key] or 0) + 1
                        end
                    end
                end
            end
        end
        boundaries(label, link, w, d, nil, edges)
        local parent, merged = {}, false
        for r = 0, regions - 1 do parent[r] = r end
        -- Stairs only when mostly sloped and actually climbing: a bumpy floor patch is floor.
        local function stair(r)
            return (slopedN[r] or 0) * 2 > (size[r] or 0) and (high[r] or 0) - (low[r] or 0) >= M.STAIR_RISE
        end
        for key, list in pairs(edges) do
            local a, b = list[1].a, list[1].b
            if stair(a) == stair(b) then
                local open = widest(list, w, d)
                local wall = walls[key] or 0
                -- ...and a constriction: a corridor's own cross-section is as wide as the
                -- corridor, and splitting there made a room every few metres along it.
                local wider = 2 * math.max(reach[a] or 0, reach[b] or 0)
                local doorway = open <= maxOpening and (wall == 0 or open <= wall)
                    and open * cell < M.CONSTRICTION * wider
                if not doorway then
                    local ra, rb = find(parent, a), find(parent, b)
                    if ra ~= rb then parent[ra] = rb; merged = true end
                end
            end
        end
        if not merged then return false end
        for i = 0, w * d - 1 do
            if label[i] >= 0 then label[i] = find(parent, label[i]) end
            if i % w == 0 then pace(w) end
        end
    end
    return true
end

local function mergeSmall(label, y, sloped, link, regions, w, cell, n)
    local cells, slopedCells, minY, maxY = {}, {}, {}, {}
    for r = 0, regions - 1 do cells[r] = {}; slopedCells[r] = 0; minY[r] = math.huge; maxY[r] = -math.huge end
    for i = 0, n - 1 do
        local l = label[i]
        if i % w == 0 then pace(w) end
        if l >= 0 then
            table.insert(cells[l], i)
            if sloped[i] then slopedCells[l] = slopedCells[l] + 1 end
            minY[l] = math.min(minY[l], y[i]); maxY[l] = math.max(maxY[l], y[i])
        end
    end
    local function isStair(r)
        return #cells[r] > 0 and slopedCells[r] * 2 > #cells[r] and maxY[r] - minY[r] >= M.STAIR_RISE
    end
    local area = cell * cell
    local changed = true
    while changed do
        changed = false
        for rid = 0, regions - 1 do
            if #cells[rid] > 0 and #cells[rid] * area < (isStair(rid) and M.MIN_STAIR_AREA or M.MIN_ROOM_AREA) then
                local border = {}
                for _, i in ipairs(cells[rid]) do
                    pace()
                    for k = 1, 8 do
                        if bit(link[i], k) then
                            local l = label[(i // w + DZ[k]) * w + (i % w + DX[k])]
                            if l >= 0 and l ~= rid then border[l] = (border[l] or 0) + 1 end
                        end
                    end
                end
                local target, total = -1, 0
                for l, c in pairs(border) do
                    if isStair(l) == isStair(rid) and c > total then target, total = l, c end
                end
                if target < 0 then for l, c in pairs(border) do if c > total then target, total = l, c end end end
                if target >= 0 then
                    for _, i in ipairs(cells[rid]) do label[i] = target; table.insert(cells[target], i); pace() end
                    slopedCells[target] = slopedCells[target] + slopedCells[rid]
                    minY[target] = math.min(minY[target], minY[rid]); maxY[target] = math.max(maxY[target], maxY[rid])
                    cells[rid] = {}
                    changed = true
                end
            end
        end
    end
    local stairs = {}
    for r = 0, regions - 1 do stairs[r] = isStair(r) end
    return stairs
end

-- walk[i], y[i], conn[i] for i = 0 .. w*d-1 (row-major, row = z). conn is the 8-bit
-- "can step this way" mask in DZ/DX order; it is symmetrised here.
-- Returns { label, regions, stairs, link, clear, boundaries }.
function M.segment(walk, y, conn, w, d, cell)
    local n = w * d
    local link = {}
    for i = 0, n - 1 do
        if i % w == 0 then pace(w) end
        local bits = 0
        if walk[i] then
            for k = 1, 8 do
                if bit(conn[i] or 0, k) then
                    local j = step(i, k, w, d)
                    if j and walk[j] and bit(conn[j] or 0, OPP[k]) then bits = bits | (1 << (k - 1)) end
                end
            end
        end
        link[i] = bits
    end
    local res = { link = link, boundaries = {}, regions = 0, stairs = {} }
    local wcells = {}
    for i = 0, n - 1 do if walk[i] then wcells[#wcells + 1] = i end; if i % w == 0 then pace(w) end end
    local label = {}
    for i = 0, n - 1 do label[i] = -1; if i % w == 0 then pace(w) end end
    res.label = label
    if #wcells == 0 then res.clear = {}; return res end

    local comp = components(walk, link, w, n)
    local noShadow, bridge = furniture(walk, comp, w, d, math.max(1, math.floor(M.FURNITURE_AREA / (cell * cell))))
    local clear, dist, INF = clearance(walk, noShadow, w, d, cell)
    local sloped = slope(walk, link, y, w, d, cell)
    res.clear = clear

    local persist = M.PERSIST
    -- Descending clearance, ascending index: a bucket order over the integer chamfer
    -- distances (table.sort cannot yield, and is the slowest step on a large raster).
    local buckets, top = {}, 0
    for i = 0, n - 1 do
        if walk[i] or bridge[i] then
            local b = dist[i]
            if b ~= INF and b > top then top = b end
            buckets[b] = buckets[b] or {}
            table.insert(buckets[b], i)
            pace()
        end
    end
    local order = {}
    for _, b in ipairs({ INF }) do for _, i in ipairs(buckets[b] or {}) do order[#order + 1] = i; pace() end end
    for b = top, 0, -1 do
        if buckets[b] then for _, i in ipairs(buckets[b]) do order[#order + 1] = i; pace() end end
    end
    local parent, peak, seen, queued = {}, {}, {}, {}
    for i = 0, n - 1 do parent[i] = i; if i % w == 0 then pace(w) end end
    local function joins(a, b, k)
        return (bridge[a] or bridge[b] or bit(link[a], k)) and sloped[a] == sloped[b]
    end
    local function absorb(i, c)
        seen[i] = true; peak[i] = c
        local me = find(parent, i)
        for k = 1, 8 do
            local j = step(i, k, w, d)
            if j and seen[j] and joins(i, j, k) then
                local r = find(parent, j)
                if r ~= me and (sloped[i] or math.min(peak[r], peak[me]) - c < persist) then
                    peak[r] = math.max(peak[r], peak[me]); parent[me] = r; me = r
                end
            end
        end
    end
    local wave, head = {}, 1
    local function flood(level)
        while head <= #wave do
            local i = wave[head]; head = head + 1
            absorb(i, level); pace()
            for k = 1, 8 do
                local j = step(i, k, w, d)
                if j and not queued[j] and not seen[j] and clear[j] == level and joins(i, j, k) and (walk[j] or bridge[j]) then
                    queued[j] = true; wave[#wave + 1] = j
                end
            end
        end
        wave, head = {}, 1
    end
    local at = 1
    while at <= #order do
        local level = clear[order[at]]
        local from = at
        while at <= #order and clear[order[at]] == level do at = at + 1; pace() end
        for t = from, at - 1 do
            local i = order[t]
            pace()
            for k = 1, 8 do
                local j = step(i, k, w, d)
                if j and seen[j] and joins(i, j, k) then queued[i] = true; wave[#wave + 1] = i; break end
            end
        end
        flood(level)
        for t = from, at - 1 do
            local i = order[t]
            if not seen[i] then queued[i] = true; wave[#wave + 1] = i; flood(level) end
            pace()
        end
    end
    local regionOf, regions = {}, 0
    for _, i in ipairs(wcells) do
        pace()
        if seen[i] then
            local r = find(parent, i)
            if not regionOf[r] then regionOf[r] = regions; regions = regions + 1 end
            label[i] = regionOf[r]
        end
    end
    local q, qh = {}, 1
    for _, i in ipairs(wcells) do if label[i] >= 0 then q[#q + 1] = i end; pace() end
    while qh <= #q do
        local i = q[qh]; qh = qh + 1
        pace()
        for k = 1, 8 do
            if bit(link[i], k) then
                local j = (i // w + DZ[k]) * w + (i % w + DX[k])
                if label[j] < 0 then label[j] = label[i]; q[#q + 1] = j end
            end
        end
    end
    res.regions = regions
    res.mergeCapHit = mergeWide(label, link, sloped, regions, w, d, math.max(1, math.floor(M.MAX_OPENING / cell + 0.5)), clear, cell, y)
    res.stairs = mergeSmall(label, y, sloped, link, regions, w, cell, n)
    boundaries(label, link, w, d, res.boundaries)
    return res
end

-- The openings out of a room: contiguous runs of its boundary edges, one per neighbour
-- per gap. Returns { { to = label, cells = { i, ... }, width = cells } }.
function M.exits(res, room, w, d)
    local byOther = {}
    for _, e in ipairs(res.boundaries) do
        if e.a == room or e.b == room then
            local other = e.a == room and e.b or e.a
            byOther[other] = byOther[other] or {}
            -- Store the edge from this room's side.
            local inside = res.label[e.i] == room and e.i or e.j
            table.insert(byOther[other], { i = inside, j = inside == e.i and e.j or e.i })
        end
    end
    local out = {}
    for other, edges in pairs(byOther) do
        for _, run in ipairs(runs(edges, w, d)) do
            local cells, seen = {}, {}
            for _, e in ipairs(run) do if not seen[e.i] then seen[e.i] = true; cells[#cells + 1] = e.i end end
            out[#out + 1] = { to = other, cells = cells, edges = run }
        end
    end
    return out
end
return M
