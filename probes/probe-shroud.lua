-- Read-only: draws the fog-of-war grid around the controlled character with AI-grid
-- walkability, to see why the frontier scanner finds no openings.
--
--     Mods.BG3Access.A11yBoot.loadDev("probe-shroud", "PS")
--     Mods.BG3Access.A11yBoot.globals.PS.run(14)
--
-- Output: <SE>/A11y/probe-shroud.txt. Legend per cell (4 m on the Nautiloid):
--   # explored + walkable   . explored, no walkable probe
--   o shrouded + walkable   (space) shrouded, nothing walkable   @ character cell
local M = {}
local Nav = _G.Nav

function M.run(radius, heightOffsets)
    radius = radius or 14
    heightOffsets = heightOffsets or { 0 }
    local api = Ext.Navigation
    local me = Nav.me()
    local p = me and Nav.positionOf(me)
    local s, reason = api.GetShroud()
    local out = {}
    local function w(fmt, ...) out[#out + 1] = string.format(fmt, ...) end
    if not p or not s then
        w("unavailable: %s %s", tostring(p), tostring(reason))
    else
        local size = 0.5 / s.Scale
        local function cellOf(x, z)
            return math.floor((x / 0.5 - s.MinX) * s.Scale), math.floor((z / 0.5 - s.MinZ) * s.Scale)
        end
        local cc, cr = cellOf(p[1], p[3])
        w("pos %.2f %.2f %.2f cell %d,%d scale %.4f size %.2fm grid %dx%d min %d,%d max %d,%d",
            p[1], p[2], p[3], cc, cr, s.Scale, size, s.Width, s.Height, s.MinX, s.MinZ, s.MaxX, s.MaxZ)
        local hist = {}
        for i = 1, #s.Cells do local b = s.Cells:byte(i); hist[b] = (hist[b] or 0) + 1 end
        local hs = {}
        for b, n in pairs(hist) do hs[#hs + 1] = b .. "=" .. n end
        table.sort(hs)
        w("values %s", table.concat(hs, " "))
        for _, dy in ipairs(heightOffsets) do
            w("--- height offset %.1f (rows: z ascending downward; columns: x ascending)", dy)
            local counts = { ["#"] = 0, ["."] = 0, o = 0, [" "] = 0 }
            for r = cr - radius, cr + radius do
                local line = {}
                for c = cc - radius, cc + radius do
                    local ch
                    if c < 0 or r < 0 or c >= s.Width or r >= s.Height then ch = "x"
                    else
                        local v = s.Cells:byte(r * s.Width + c + 1)
                        local x0, z0 = s.MinX * 0.5 + c * size, s.MinZ * 0.5 + r * size
                        local walk = false
                        for i = 1, 3 do for j = 1, 3 do
                            if not walk then
                                local q = api.SampleSurface({ x0 + (i - 0.5) * size / 3, p[2] + dy, z0 + (j - 0.5) * size / 3 })
                                if q then walk = true end
                            end
                        end end
                        if v >= 128 then ch = walk and "#" or "." else ch = walk and "o" or " " end
                        counts[ch] = counts[ch] + 1
                        if c == cc and r == cr then ch = "@" end
                    end
                    line[#line + 1] = ch
                end
                w("%4d |%s|", r, table.concat(line))
            end
            w("counts explored+walk=%d explored=%d shrouded+walk=%d shrouded=%d",
                counts["#"], counts["."], counts.o, counts[" "])
        end
    end
    Ext.IO.SaveFile("A11y/probe-shroud.txt", table.concat(out, "\n"))
    _P("probe-shroud written, " .. #out .. " lines")
end
return M
