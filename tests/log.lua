-- One way to log (lua/a11y-log.lua) over a fake file system, clock and timer.
local root = assert(arg[1])
local L = assert(loadfile(root .. "/lua/a11y-log.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local files, printed, timers, now, saves = {}, {}, {}, 100, 0
local function encode(value)
    -- A small stable JSON encoder (the game's is Ext.Json.Stringify); functions it refuses.
    local kind = type(value)
    if kind == "string" then return '"' .. value:gsub('"', '\\"') .. '"' end
    if kind == "number" or kind == "boolean" then return tostring(value) end
    if kind ~= "table" then error("cannot encode a " .. kind) end
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        local v = value[k]; if v == nil then v = value[tonumber(k)] end
        parts[#parts + 1] = '"' .. k .. '":' .. encode(v)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end
L.io = {
    load = function(path) return files[path] end,
    save = function(path, text) files[path] = text; saves = saves + 1 end,
    print = function(text) printed[#printed + 1] = text end,
    encode = encode,
    time = function() return now end,
    after = function(ms, fn) timers[#timers + 1] = { at = now + ms / 1000, fn = fn }; return true end,
}
local function runTimers()
    local due = timers; timers = {}
    for _, t in ipairs(due) do now = math.max(now, t.at); t.fn() end
end
local function lines(path)
    local out = {}
    for line in (files[path] or ""):gmatch("[^\n]+") do out[#out + 1] = line end
    return out
end

-- Each Lua state is a session of its own, counted on disk.
files["A11y/log-session.txt"] = "6"
local world = L.channel("world-nav", { console = true })
check(L.channel("world-nav") == world, "the same name is the same channel")
world.record("command", { action = "next", items = 3 })
local FILE = "A11y/log-007-world-nav-1.txt"
check(files[FILE] == nil and #timers == 1, "nothing is written at once; one write is due")
runTimers()
check(files["A11y/log-session.txt"] == "7", "the session counter moves on: " .. tostring(files["A11y/log-session.txt"]))
check(lines(FILE)[1] == '100.000 command {"action":"next","items":3}', "one compact line, the time first: " .. tostring(lines(FILE)[1]))
check(printed[1] == '[world-nav] 100.000 command {"action":"next","items":3}', "and the same line in the extender log")

-- A write at most once a second, and only with something new.
local before = saves
now = 100.2; world.line("context %s", "world HUD")
now = 100.4; world.line("plain text with 100% and no values")
check(#timers == 1 and timers[1].at >= 101, "lines within the second wait for one write")
runTimers()
check(saves == before + 1 and #lines(FILE) == 3, "two lines, one write")
check(lines(FILE)[3]:find("100% and no values", 1, true), "a line without values is not formatted")
L.flush(false)
check(saves == before + 1, "nothing new, nothing written")

-- The same line again is counted, the run said once it ends.
for i = 1, 5 do now = 102 + i; world.record("context", { reason = "graph screen owns input" }) end
runTimers()
local file = lines(FILE)
check(#file == 5 and file[4]:find('context {"reason":"graph screen owns input"}', 1, true)
    and file[5]:find("repeated: the line above 5 times in all, first at 103.000, last at 107.000 so far", 1, true),
    "a run in progress is written once with its count so far: " .. tostring(file[5]))
now = 108; world.record("command", { action = "back" })
runTimers()
file = lines(FILE)
check(file[5] == "107.000 repeated: the line above 5 times in all, first at 103.000, last at 107.000"
    and file[6]:find('command {"action":"back"}', 1, true) and #file == 6, "the run is said once when a new line comes")
local console = table.concat(printed, "\n")
check(select(2, console:gsub("graph screen owns input", "")) == 1 and console:find("repeated: the line above 5 times", 1, true)
    and not console:find("so far", 1, true), "the extender log gets the line once and the final count, never a count so far")

-- A value JSON cannot take is written as text, and said once per kind.
now = 110
world.record("aim", { target = "Spider", fn = print })
world.record("aim", { target = "Goblin", fn = print })
runTimers()
file = lines(FILE)
check(file[7]:find("a aim record holds a value JSON cannot take", 1, true) and file[8]:find('"target":"Spider"', 1, true)
    and file[8]:find('"fn":"function', 1, true) and file[9]:find('"target":"Goblin"', 1, true) and #file == 9,
    "the record is kept whole with the odd value as text, and the reason said once")

-- A full part is sealed with the next part's name; nothing is lost.
local trace = L.channel("combat-trace", { partBytes = 200 })
for i = 1, 12 do now = 120 + i; trace.line("click %d on Spider at 1.0,2.0,3.0", i) end
runTimers()
local p1, p2, p3 = "A11y/log-007-combat-trace-1.txt", "A11y/log-007-combat-trace-2.txt", "A11y/log-007-combat-trace-3.txt"
check(files[p1] and files[p2] and files[p3], "the trace rolled into three parts")
local all, seen = {}, {}
for _, path in ipairs({ p1, p2, p3, "A11y/log-007-combat-trace-4.txt" }) do
    for _, line in ipairs(lines(path)) do all[#all + 1] = line; local n = line:match("click (%d+)"); if n then seen[tonumber(n)] = true end end
end
for i = 1, 12 do check(seen[i], "click " .. i .. " is in a part") end
check(lines(p1)[#lines(p1)]:find("part 1 full at", 1, true) and lines(p1)[#lines(p1)]:find(p2, 1, true),
    "a sealed part names the next")
check(lines(p2)[1]:find("continued from " .. p1, 1, true), "the next part names the one before")
check(console:find("combat-trace", 1, true) == nil and table.concat(printed, "\n"):find("[log] combat-trace: part 1 full", 1, true),
    "a file-only channel says in the extender log that a part was sealed")

-- A crash recorder writes each line at once.
before = saves
local box = L.channel("blackbox", { immediate = true })
box.record("attach", { screen = "Inventory" })
check(saves == before + 1 and files["A11y/log-007-blackbox-1.txt"]:find('attach {"screen":"Inventory"}', 1, true),
    "an immediate channel is on disk before the call returns")

-- A slow write is said with the next one.
local clockAt = 0
L.io.clock = function() clockAt = clockAt + 6; return clockAt end
now = 130; world.line("first after a slow write")
runTimers()
now = 132; world.line("second")
runTimers()
L.io.clock = nil
check(lines("A11y/log-007-log-1.txt")[1] and lines("A11y/log-007-log-1.txt")[1]:find("the last write took 6.0 ms", 1, true),
    "a write past the limit is said in the log's own channel: " .. tostring(lines("A11y/log-007-log-1.txt")[1]))

-- Closing ends every run: a stop leaves no count "so far".
now = 140; world.line("same"); now = 141; world.line("same")
L.flush(true)
file = lines(FILE)
check(file[#file]:find("repeated: the line above 2 times in all", 1, true) and not file[#file]:find("so far", 1, true),
    "a closing flush writes the final count")

-- A new Lua state is a new session: nothing of the last one is written over.
local kept = files[FILE]
L.reset()
L.channel("world-nav", { console = true }).line("after the reload")
runTimers()
check(files[FILE] == kept and files["A11y/log-008-world-nav-1.txt"]:find("after the reload", 1, true),
    "the next session writes its own files")

-- A timer that never fires does not hold the log back: the next line after five seconds writes.
L.io.after = function() return true end
now = 200; L.channel("world-nav").line("waiting")
now = 206; L.channel("world-nav").line("still waiting")
check(files["A11y/log-008-world-nav-1.txt"]:find("still waiting", 1, true), "a lost timer is noticed and the log written")
L.io.after = function(ms, fn) timers[#timers + 1] = { at = now + ms / 1000, fn = fn }; return true end

-- A failing save or encoder never reaches the caller.
L.io.save = function() error("disk gone") end
check(L.channel("world-nav").line("still fine") == true, "a line returns normally")
runTimers()
check(table.concat(printed, "\n"):find("cannot write A11y/log-008-world-nav-1.txt: ", 1, true), "and the failed write is said")

print("Log: " .. checks .. " checks passed")
