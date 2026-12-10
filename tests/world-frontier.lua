local root = assert(arg[1])
local F = assert(loadfile(root .. "/lua/a11y-world-frontier.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

-- 10x10 cells over tiles 0..80 (scale 0.125 cells per tile; a tile is 0.5 m, so cells are
-- 4 m and the grid covers x 0..40 m, z 0..40 m). Row 0 is at MinZ, as in the game.
local W, H = 10, 10
local values = {}
for i = 1, W * H do values[i] = 0 end
local function set(c, r, v) values[r * W + c + 1] = v end
for c = 2, 4 do set(c, 4, 255); set(c, 5, 255) end -- explored stretch of an east-west corridor
set(3, 3, 255)                                      -- explored but unwalkable (a wall seen from inside)
local function shroud()
    local bytes = {}
    for i = 1, #values do bytes[i] = string.char(values[i]) end
    return { Scale = 0.125, MinX = 0, MinZ = 0, MaxX = 80, MaxZ = 80, Width = W, Height = H, Cells = table.concat(bytes) }
end
local function rowOf(z) return math.floor(z / 4) end
local function colOf(x) return math.floor(x / 4) end
-- Walkable: the corridor (rows 4-5, every column) and a sealed pocket at (8, 8).
local samples = 0
local function sample(p)
    samples = samples + 1
    local r, c = rowOf(p[3]), colOf(p[1])
    if r == 4 or r == 5 or (r == 8 and c == 8) then return { p[1], 0, p[3] } end
end
local center = { 14, 0, 18 } -- inside explored cell (3, 4)

local openings = F.compute(shroud(), sample, center, 20)
check(#openings == 2, "two openings: the corridor's unexplored ends, got " .. #openings)
local ids = {}
for _, o in ipairs(openings) do ids[o.id] = o end
check(ids["frontier/1:4"] and ids["frontier/5:4"], "openings at the west and east ends of the explored stretch")
check(ids["frontier/1:4"].cells == 2 and ids["frontier/5:4"].cells == 2, "each end spans both corridor rows")
do
    -- Every cell of an opening is named, so what is known of it outlasts its first cell.
    local found = {}
    for _, o in ipairs(F.openings(shroud(), sample, 0)) do found[o.id] = o end
    local keys = found["frontier/1:4"] and found["frontier/1:4"].keys or {}
    table.sort(keys)
    check(#keys == 2 and keys[1] == "1:4" and keys[2] == "1:5", "an opening lists all its cells: " .. table.concat(keys, ","))
end
local west = ids["frontier/1:4"].position
check(colOf(west[1]) == 1 and (rowOf(west[3]) == 4 or rowOf(west[3]) == 5),
    "an opening is placed on walkable ground inside its own frontier cell")
check(openings[1].distance <= openings[2].distance, "nearest opening first")
for _, o in ipairs(openings) do
    check(colOf(o.position[1]) ~= 8, "the sealed pocket with no explored neighbour is not offered")
end

-- Fog pushed back: exploring the west end moves that opening one cell further west.
set(1, 4, 255); set(1, 5, 255)
openings = F.compute(shroud(), sample, center, 20)
ids = {}
for _, o in ipairs(openings) do ids[o.id] = o end
check(ids["frontier/0:4"] and ids["frontier/5:4"] and not ids["frontier/1:4"], "the opening follows the edge of the fog")

-- Range: a far opening is left out.
openings = F.compute(shroud(), sample, center, 6)
check(#openings == 0, "openings beyond the scanner range are left out, got " .. #openings)

-- Nothing explored nearby (or no data): no openings, no errors.
check(#F.compute({ Scale = 0.125, MinX = 0, MinZ = 0, MaxX = 80, MaxZ = 80, Width = W, Height = H,
    Cells = string.rep("\0", W * H) }, sample, center, 40) == 0, "an unexplored level offers nothing")
check(#F.compute({}, sample, center, 20) == 0, "missing shroud data offers nothing")
-- Live Nautiloid grid (2026-11-20): Scale 0.125, Min (-592, -957) tiles. The party at
-- (42.7, -423.9) must land inside the explored patch (columns 78-94, rows 5-22).
do
    local live = { Scale = 0.125, MinX = -592, MinZ = -957, MaxX = 663, MaxZ = 140, Width = 157, Height = 138 }
    local c = math.floor((42.7 / F.TILE - live.MinX) * live.Scale)
    local r = math.floor((-423.9 / F.TILE - live.MinZ) * live.Scale)
    check(c == 84 and r == 13, "a world position maps to its tile-unit shroud cell, got " .. c .. ":" .. r)
end
print("world-frontier: " .. checks .. " checks passed")
