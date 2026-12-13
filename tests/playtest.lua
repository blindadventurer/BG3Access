-- The live test's journal (lua/a11y-playtest.lua) over a fake file system and clock.
local root = assert(arg[1])
local P = assert(loadfile(root .. "/lua/a11y-playtest.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local files, now, saves = {}, 0, 0
local function encode(value)
    -- A small stable JSON encoder for flat tables (the game's is Ext.Json.Stringify).
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        local v = value[k]
        local text = type(v) == "string" and ('"' .. v:gsub('"', '\\"') .. '"') or tostring(v)
        parts[#parts + 1] = '"' .. k .. '":' .. text
    end
    return "{" .. table.concat(parts, ",") .. "}"
end
local subscribed, unsubscribed
P.io = {
    load = function(path) return files[path] end,
    save = function(path, text) files[path] = text; saves = saves + 1 end,
    encode = encode,
    time = function() return now end,
    date = function() return "2026-11-30" end,
    clock = function() return "21:00:00" end,
    subscribe = function(fn) subscribed = fn; return 1 end,
    unsubscribe = function(id) unsubscribed = id end,
}
local FILE = "A11y/playtest-2026-11-30.jsonl"

-- The first event is written at once; the next ones wait for the flush interval.
check(P.record("screen", { state = "attach", screen = "HotBar" }), "an event is recorded")
check(files[FILE] and files[FILE]:find('"kind":"screen"', 1, true) and files[FILE]:find('"screen":"HotBar"', 1, true)
    and files[FILE]:find('"at":"21:00:00"', 1, true), "the first event reaches the day's file with its time")
local before = saves
P.record("activate", { screen = "HotBar", key = "sections/ClassHotBar", label = "Barbarian", ok = false })
check(saves == before and P.status().dirty, "the next event waits for the flush interval")
now = now + P.FLUSH_SECONDS
check(type(subscribed) == "function", "the journal flushes from the game's tick")
subscribed()
check(saves == before + 1 and files[FILE]:find('"ok":false', 1, true) and not P.status().dirty,
    "the tick writes what was pending")

-- A table, a function or a long message never break the journal.
check(P.record("error", { where = "world", message = string.rep("x", 1000), trace = {}, fn = print }),
    "odd values are kept as text")
P.flush(true)
local lastLine
for line in files[FILE]:gmatch("[^\n]+") do lastLine = line end
check(lastLine:find('"where":"world"', 1, true) and #lastLine < 600, "a long message is cut: " .. #lastLine)
check(P.error("graph", "boom") and files[FILE] ~= nil, "errors have their own entry point")

-- An encoder that throws loses that event only.
local good = P.io.encode
P.io.encode = function() error("encode failed") end
check(P.record("tooltip", { found = false }) == false, "a failing event returns false instead of raising")
P.io.encode = good

-- A new session the same day appends to the file instead of starting it over.
local kept = files[FILE]
P.reset()
P.record("level", { level = "WLD_Main_A" })
P.flush(true)
check(files[FILE]:sub(1, #kept) == kept and files[FILE]:find('"level":"WLD_Main_A"', 1, true),
    "a later session keeps the morning's events and adds its own")

-- Past the size cap a new part starts.
P.reset()
local cap = P.MAX_BYTES
P.MAX_BYTES = #files[FILE] + 200
for i = 1, 10 do P.record("activate", { key = "row/" .. i, ok = true }) end
P.flush(true)
check(files["A11y/playtest-2026-11-30-2.jsonl"] ~= nil, "a full file rolls over to part 2")
P.MAX_BYTES = cap

-- A hot reload loads a new module: it ends the old one's flush before starting its own.
do
    P.reset(); P.MAX_BYTES = 1000000
    P.record("screen", { state = "attach", screen = "Before" })
    P.record("screen", { state = "attach", screen = "Unsaved" })
    local again = assert(loadfile(root .. "/lua/a11y-playtest.lua"))()
    again.io = P.io
    again.record("screen", { state = "attach", screen = "After" })
    check(unsubscribed == 1 and _G.A11Y_PLAYTEST_TICK == 1, "a reload ends the old flush and keeps one running")
    again.flush(true)
    local text = files[FILE] or ""
    check(text:find('"Unsaved"', 1, true) and text:find('"After"', 1, true) and text:find('"Unsaved"', 1, true) < text:find('"After"', 1, true),
        "the lines the old module had not saved are kept, before the new ones")
end

print("Playtest journal: " .. checks .. " checks passed")
