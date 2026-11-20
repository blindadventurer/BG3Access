local root = assert(arg[1])
local F = assert(loadfile(root .. "/lua/a11y-world-frontier.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

-- 10x10 cells of 8 m (scale 0.125) over x 0..80, z 0..80; row 0 is the north edge (z 80).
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
local function rowOf(z) return math.floor((80 - z) / 8) end
local function colOf(x) return math.floor(x / 8) end
-- Walkable: the corridor (rows 4-5, every column) and a sealed pocket at (8, 8).
local samples = 0
local function sample(p)
    samples = samples + 1
    local r, c = rowOf(p[3]), colOf(p[1])
    if r == 4 or r == 5 or (r == 8 and c == 8) then return { p[1], 0, p[3] } end
end
local center = { 28, 0, 44 } -- inside explored cell (3, 4)

local openings = F.compute(shroud(), sample, center, 40)
check(#openings == 2, "two openings: the corridor's unexplored ends, got " .. #openings)
local ids = {}
for _, o in ipairs(openings) do ids[o.id] = o end
check(ids["frontier/1:4"] and ids["frontier/5:4"], "openings at the west and east ends of the explored stretch")
check(ids["frontier/1:4"].cells == 2 and ids["frontier/5:4"].cells == 2, "each end spans both corridor rows")
local west = ids["frontier/1:4"].position
check(colOf(west[1]) == 1 and (rowOf(west[3]) == 4 or rowOf(west[3]) == 5),
    "an opening is placed on walkable ground inside its own frontier cell")
check(openings[1].distance <= openings[2].distance, "nearest opening first")
for _, o in ipairs(openings) do
    check(colOf(o.position[1]) ~= 8, "the sealed pocket with no explored neighbour is not offered")
end

-- Fog pushed back: exploring the west end moves that opening one cell further west.
set(1, 4, 255); set(1, 5, 255)
openings = F.compute(shroud(), sample, center, 40)
ids = {}
for _, o in ipairs(openings) do ids[o.id] = o end
check(ids["frontier/0:4"] and ids["frontier/5:4"] and not ids["frontier/1:4"], "the opening follows the edge of the fog")

-- Range: a far opening is left out.
openings = F.compute(shroud(), sample, center, 12)
check(#openings == 0, "openings beyond the scanner range are left out, got " .. #openings)

-- Nothing explored nearby (or no data): no openings, no errors.
check(#F.compute({ Scale = 0.125, MinX = 0, MinZ = 0, MaxX = 80, MaxZ = 80, Width = W, Height = H,
    Cells = string.rep("\0", W * H) }, sample, center, 40) == 0, "an unexplored level offers nothing")
check(#F.compute({}, sample, center, 40) == 0, "missing shroud data offers nothing")
print("world-frontier: " .. checks .. " checks passed")
