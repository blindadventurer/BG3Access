local root = assert(arg[1])
local R = assert(loadfile(root .. "/lua/a11y-world-rooms.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

-- Build a raster from rows of characters: '.' floor, '#' wall. Row 1 of the picture is the
-- northmost (highest z); the raster's row 0 is the southmost.
local function raster(picture, cell)
    local d, w = #picture, #picture[1]
    local walk, y, conn = {}, {}, {}
    for r = 1, d do
        local z = d - r
        for x = 0, w - 1 do
            local i = z * w + x
            walk[i] = picture[r]:sub(x + 1, x + 1) == "."
            y[i] = 0
        end
    end
    for i = 0, w * d - 1 do
        local bits = 0
        if walk[i] then
            for k = 1, 8 do
                local gz, gx = i // w + R.DZ[k], i % w + R.DX[k]
                if gz >= 0 and gx >= 0 and gz < d and gx < w and walk[gz * w + gx] then bits = bits | (1 << (k - 1)) end
            end
        end
        conn[i] = bits
    end
    return walk, y, conn, w, d, cell or 0.5
end
local function count(res, w, d)
    local seen, n = {}, 0
    for i = 0, w * d - 1 do
        local l = res.label[i]
        if l >= 0 and not seen[l] then seen[l] = true; n = n + 1 end
    end
    return n
end
local function at(res, w, d, x, rowFromTop) return res.label[(d - rowFromTop) * w + x] end

-- Two 10 x 7 m rooms (0.5 m cells) divided by a wall with a 1.5 m doorway.
local wall = "#" .. string.rep(".", 20) .. "#" .. string.rep(".", 20) .. "#"
local door = "#" .. string.rep(".", 41) .. "#"
local edge = string.rep("#", 43)
local picture = { edge }
for r = 1, 14 do picture[#picture + 1] = (r >= 6 and r <= 8) and door or wall end
picture[#picture + 1] = edge
local walk, y, conn, w, d, cell = raster(picture)
local res = R.segment(walk, y, conn, w, d, cell)
check(count(res, w, d) == 2, "a doorway divides two rooms, got " .. count(res, w, d))
local west, east = at(res, w, d, 5, 3), at(res, w, d, 30, 3)
check(west >= 0 and east >= 0 and west ~= east, "the rooms on either side of the wall differ")
local exits = R.exits(res, west, w, d)
check(#exits == 1 and exits[1].to == east, "the west room has one exit, into the east room, got " .. #exits)
check(#exits[1].cells >= 1 and #exits[1].cells <= 4, "the exit spans the doorway, not the wall")

-- A wide archway (5 m) is the space carrying on: one room.
local arch = "#" .. string.rep(".", 41) .. "#"
picture = { edge }
for r = 1, 14 do picture[#picture + 1] = (r >= 3 and r <= 12) and arch or wall end
picture[#picture + 1] = edge
walk, y, conn, w, d, cell = raster(picture)
res = R.segment(walk, y, conn, w, d, cell)
check(count(res, w, d) == 1, "an archway wider than a door joins one room, got " .. count(res, w, d))

-- A crate in the middle of a hall does not split it.
picture = { edge }
for r = 1, 14 do
    local row = "#" .. string.rep(".", 41) .. "#"
    if r >= 7 and r <= 8 then row = "#" .. string.rep(".", 20) .. "##" .. string.rep(".", 19) .. "#" end
    picture[#picture + 1] = row
end
picture[#picture + 1] = edge
walk, y, conn, w, d, cell = raster(picture)
res = R.segment(walk, y, conn, w, d, cell)
check(count(res, w, d) == 1, "a crate in a hall leaves one room, got " .. count(res, w, d))

-- A wall with no gap: two rooms and no exit between them.
picture = { edge }
for r = 1, 14 do picture[#picture + 1] = wall end
picture[#picture + 1] = edge
walk, y, conn, w, d, cell = raster(picture)
res = R.segment(walk, y, conn, w, d, cell)
west = at(res, w, d, 5, 3)
check(count(res, w, d) == 2 and #R.exits(res, west, w, d) == 0, "sealed rooms have no exit")

-- Corridor between two rooms: room - 1.5 m wide, 6 m long corridor - room.
picture = { string.rep("#", 50) }
for r = 1, 16 do
    local row
    if r >= 7 and r <= 9 then row = "#" .. string.rep(".", 16) .. string.rep(".", 16) .. string.rep(".", 16) .. "#"
    else row = "#" .. string.rep(".", 16) .. string.rep("#", 16) .. string.rep(".", 16) .. "#" end
    picture[#picture + 1] = row
end
picture[#picture + 1] = string.rep("#", 50)
walk, y, conn, w, d, cell = raster(picture)
res = R.segment(walk, y, conn, w, d, cell)
local a, b = at(res, w, d, 5, 3), at(res, w, d, 44, 3)
check(a ~= b, "rooms at either end of a corridor differ")
check(#R.exits(res, a, w, d) == 1, "the west room's only exit leads into the corridor")

-- A 3 m corridor, 30 m long, with an alcove every 8 m (the Nautiloid's, 2026-11-20): its
-- cross-sections are as wide as the corridor, not doorways, so it stays one space.
picture = { string.rep("#", 62) }
for r = 1, 10 do
    local row = {}
    for x = 1, 62 do
        local floor = x > 1 and x < 62 and r >= 3 and r <= 8
        local alcove = x > 1 and x < 62 and (r == 1 or r == 2) and (x % 16 >= 4 and x % 16 <= 8)
        row[x] = (floor or alcove) and "." or "#"
    end
    picture[#picture + 1] = table.concat(row)
end
picture[#picture + 1] = string.rep("#", 62)
walk, y, conn, w, d, cell = raster(picture)
res = R.segment(walk, y, conn, w, d, cell)
check(count(res, w, d) == 1, "a corridor with alcoves is one space, got " .. count(res, w, d))

-- Empty raster: no rooms, no errors.
res = R.segment({ [0] = false }, { [0] = 0 }, { [0] = 0 }, 1, 1, 0.5)
check(res.regions == 0, "no walkable cell, no room")

-- Through the host's pace a build yields when the frame's shared slice is spent, however its
-- loops weigh their steps: a row of 520 ground samples paced once no longer runs a whole raster
-- in one slice. The host's pace (h.pace) is faked here by its rule: yield once the slice ends.
do
    local now, ends = 0, 0
    R.yield = function() if now >= ends then coroutine.yield() end end
    local rows, slices = 0, 0
    local co = coroutine.create(function()
        for _ = 1, 520 do
            now = now + 3.6 -- one row of ground samples, in milliseconds
            rows = rows + 1
            R.pace(520)
        end
    end)
    while coroutine.status(co) ~= "dead" do
        ends = now + 4
        local before = rows
        assert(coroutine.resume(co))
        slices = slices + 1
        check(rows - before <= 2, "a slice runs over its 4 ms by one row at most, ran " .. (rows - before))
    end
    check(slices >= 260, "the raster is spread over many ticks, got " .. slices)
    -- Light steps between checks: the slice is still kept.
    now = 0; local steps = 0
    co = coroutine.create(function() for _ = 1, 100000 do now = now + 0.001; steps = steps + 1; R.pace() end end)
    ends = 4
    assert(coroutine.resume(co))
    check(steps >= 3800 and steps <= 4300, "light steps stop near the end of the slice, at " .. steps)
    R.yield = nil
end
print("world-rooms: " .. checks .. " checks passed")
