-- One way to log (2026-12-09): every log line of the layer goes through here, into files that
-- lose nothing and, where a channel asks for it, into the extender's log.
--
-- Before this each writer had its own way, and most of them lost lines: the world's records
-- kept the last 100 in world-diagnostics.json, the combat trace the last 400, the black box the
-- last 120, and the world's records went to the extender log as JSON over a hundred lines each,
-- 40 to 100 ms a record (the d-pad lag of 2026-12-08). The rules, written out in our workspace's
-- docs/logging.md:
--
--   - Nothing is dropped by construction. Ext.IO can only rewrite a whole file, so a channel
--     writes into parts: Script Extender/A11y/log-<session>-<channel>-<part>.txt. A part that
--     reaches its size is sealed with a line naming the next part, and the next part starts by
--     naming the one before. The session number is new for every Lua state (a launch, a save
--     loaded), counted in A11y/log-session.txt, so no session writes over another.
--   - One line per record: the time in seconds, then the text. A record is its kind and its data
--     as compact JSON. A value JSON cannot take is written as text, and the channel says so once
--     per kind.
--   - The same line again, the time aside, is counted instead of written. When a different line
--     comes, one line says how often and when: "repeated: the line above 7 times in all, first
--     at T, last at T". A file written meanwhile ends with the count so far. So a caller keeps
--     its times out of its text: the line has its own.
--   - Files are written at most once a second, and only a channel with something new. The
--     extender log gets the same lines, one Print a second. A crash recorder (immediate) is
--     written at once into small parts, since a crash leaves no second.
--   - Where a limit is reached the log says so: a sealed part, a value JSON cannot take, a write
--     that failed, a write that took SLOW_WRITE_MS or more.
--
-- Nothing here may fail its caller: every entry point is wrapped in pcall.
local M = {}
-- A part is rewritten whole on every flush, so its size is the cost of a write late in it.
M.PART_BYTES = 128 * 1024
M.IMMEDIATE_PART_BYTES = 64 * 1024
M.FLUSH_SECONDS = 1
M.SLOW_WRITE_MS = 5
M.FOLDER = "A11y/"
M.SESSION_FILE = "A11y/log-session.txt"
-- Session numbers run 1..KEEP_SESSIONS and then start over, writing over the oldest session's
-- files: Ext.IO cannot delete, and a tester's A11y folder must not fill up (2026-12-11). A later
-- part the newer session did not reach stays from the older one: go by the files' times.
M.KEEP_SESSIONS = 30

-- Injected for tests; the game's own functions otherwise.
M.io = nil
local game
local function port()
    if M.io then return M.io end
    if not game then
        game = {
            load = function(path) return Ext.IO.LoadFile(path) end,
            save = function(path, text) Ext.IO.SaveFile(path, text) end,
            print = function(text) Ext.Utils.Print(text) end,
            encode = function(value) return Ext.Json.Stringify(value, { Beautify = false }) end,
            time = function() return Ext.Utils.MonotonicTime() / 1000 end,
            -- Milliseconds to a microsecond where the extender has it, for the write's own cost.
            clock = function()
                local micro = Ext.Utils.MicrosecTime
                return micro and micro() / 1000 or Ext.Utils.MonotonicTime()
            end,
            after = function(ms, fn)
                local wait = Ext.Timer and Ext.Timer.WaitForRealtime
                if not wait then return false end
                wait(ms, fn)
                return true
            end,
        }
    end
    return game
end

local session -- chosen on the first line this Lua state writes
local channels, order = {}, {}
local pending, pendingSince, lastFlushAt, slowNote = false, nil, -math.huge, nil

local function sessionNumber(io)
    if session then return session end
    local ok, text = pcall(io.load, M.SESSION_FILE)
    local last = ok and type(text) == "string" and tonumber(text:match("%d+")) or 0
    session = last % M.KEEP_SESSIONS + 1
    pcall(io.save, M.SESSION_FILE, tostring(session))
    return session
end

local function fileName(io, name, part)
    return string.format("%slog-%03d-%s-%d.txt", M.FOLDER, sessionNumber(io), name, part)
end

local function stamp(at) return string.format("%.3f", at) end

local function repeatText(run)
    return string.format("repeated: the line above %d times in all, first at %s, last at %s",
        run.count, stamp(run.firstAt), stamp(run.lastAt))
end

-- The whole part, rewritten; a run still counting is added as it stands.
local function write(ch, io)
    local text = table.concat(ch.lines, "\n") .. "\n"
    if ch.run then text = text .. stamp(ch.run.lastAt) .. " " .. repeatText(ch.run) .. " so far\n" end
    local file = fileName(io, ch.name, ch.part)
    local ok, err = pcall(io.save, file, text)
    ch.dirty = false
    if not ok and ch.saveError ~= tostring(err) then
        ch.saveError = tostring(err)
        pcall(io.print, "[log] " .. ch.name .. ": cannot write " .. file .. ": " .. tostring(err))
    elseif ok then
        ch.saveError = nil
    end
    return ok
end

local function printConsole(ch, io)
    if #ch.console == 0 then return 0 end
    local count = #ch.console
    pcall(io.print, table.concat(ch.console, "\n"))
    ch.console = {}
    return count
end

local function push(ch, line)
    ch.lines[#ch.lines + 1] = line
    ch.bytes = ch.bytes + #line + 1
    if ch.tag then ch.console[#ch.console + 1] = ch.tag .. line end
end

-- A full part is written a last time with a line naming the next, which starts by naming it.
local function seal(ch, io, at)
    local was, nextFile = fileName(io, ch.name, ch.part), fileName(io, ch.name, ch.part + 1)
    local note = string.format("part %d full at %d bytes, continues in %s", ch.part, ch.bytes, nextFile)
    push(ch, stamp(at) .. " " .. note)
    write(ch, io)
    if not ch.tag then pcall(io.print, "[log] " .. ch.name .. ": " .. note) end
    ch.part, ch.lines, ch.bytes = ch.part + 1, {}, 0
    push(ch, stamp(at) .. " continued from " .. was)
end

local function commit(ch, io, at, text)
    local line = stamp(at) .. " " .. text
    if ch.part == 0 then ch.part = 1 end
    if #ch.lines > 0 and ch.bytes + #line + 1 > ch.partBytes then seal(ch, io, at) end
    push(ch, line)
    ch.dirty = true
end

local function closeRun(ch, io)
    local run = ch.run
    if not run then return end
    ch.run = nil
    commit(ch, io, run.lastAt, repeatText(run))
end

local function schedule(ch, io)
    if ch.immediate then
        write(ch, io); printConsole(ch, io)
        return
    end
    local now = io.time()
    if pending then
        -- A timer that never came (a state change in between) does not hold the log back.
        if now - pendingSince >= 5 * M.FLUSH_SECONDS then M.flush(false) end
        return
    end
    pending, pendingSince = true, now
    local wait = math.max(0, M.FLUSH_SECONDS - (now - lastFlushAt))
    local ok, scheduled = pcall(io.after, math.floor(wait * 1000 + 0.5), function() M.flush(false) end)
    if not (ok and scheduled) then M.flush(false) end
end

local function add(ch, text)
    local io = port()
    local now = io.time()
    if text == ch.last then
        if ch.run then ch.run.count, ch.run.lastAt = ch.run.count + 1, now
        else ch.run = { count = 2, firstAt = ch.lastAt, lastAt = now } end
        ch.dirty = true
    else
        closeRun(ch, io)
        ch.last, ch.lastAt = text, now
        commit(ch, io, now, text)
    end
    schedule(ch, io)
end

-- A copy JSON can take: other values as text, a table met again as "<cycle>".
local function plain(value, seen)
    local kind = type(value)
    if kind == "string" or kind == "boolean" then return value end
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then return tostring(value) end
        return value
    end
    if kind ~= "table" then return tostring(value) end
    if seen[value] then return "<cycle>" end
    seen[value] = true
    local out = {}
    for k, v in pairs(value) do
        local key = (type(k) == "number" or type(k) == "string") and k or tostring(k)
        out[key] = plain(v, seen)
    end
    seen[value] = nil
    return out
end

local function encode(io, value)
    local ok, json = pcall(io.encode, value)
    if ok and type(json) == "string" then return json end
    local fault = tostring(ok and "not text" or json)
    local okPlain, text = pcall(io.encode, plain(value, {}))
    if okPlain and type(text) == "string" then return text, fault end
    return nil, fault
end

--- A channel: one stream of lines with its own files. The same name gives the same channel.
--- options.console: also print each line to the extender log as "[<tag or name>] <line>".
--- options.immediate: write each line at once (a crash recorder), into smaller parts.
--- options.partBytes: the size at which a part is sealed.
function M.channel(name, options)
    local ch = channels[name]
    if ch then return ch end
    options = options or {}
    ch = { name = tostring(name), immediate = options.immediate == true,
        tag = options.console and ("[" .. tostring(options.tag or name) .. "] ") or nil,
        part = 0, lines = {}, bytes = 0, console = {}, dirty = false, faults = {} }
    ch.partBytes = options.partBytes or (ch.immediate and M.IMMEDIATE_PART_BYTES or M.PART_BYTES)
    channels[ch.name] = ch
    order[#order + 1] = ch

    --- A line of text; with more arguments, a format and its values, formatted here.
    function ch.line(text, ...)
        return pcall(function(...)
            if select("#", ...) > 0 then
                local ok, formatted = pcall(string.format, text, ...)
                text = ok and formatted or ("format error (" .. tostring(formatted) .. "): " .. tostring(text))
            end
            add(ch, tostring(text))
        end, ...)
    end
    --- A record: its kind, then its data as one line of JSON.
    function ch.record(kind, data)
        return pcall(function()
            kind = tostring(kind)
            local text = kind
            if data ~= nil then
                local json, fault = encode(port(), data)
                if fault and not ch.faults[kind] then
                    ch.faults[kind] = true
                    add(ch, "log: a " .. kind .. " record holds a value JSON cannot take (" .. fault
                        .. "); " .. (json and "such values are written as text" or "the record is written without its data"))
                end
                text = kind .. " " .. (json or "unwritable")
            end
            add(ch, text)
        end)
    end
    function ch.file() return ch.part > 0 and fileName(port(), ch.name, ch.part) or nil end
    return ch
end

--- Write every channel with something new. close: also end each run of repeats (on a stop or a
--- state change, so the count is not left as "so far").
function M.flush(close)
    return pcall(function()
        pending = false
        local io = port()
        local any = false
        for _, ch in ipairs(order) do
            if close then closeRun(ch, io) end
            if ch.dirty or #ch.console > 0 then any = true end
        end
        if not any then return end
        -- The last slow write is said with the next one, not in a write of its own.
        if slowNote then
            local note = slowNote
            slowNote = nil
            commit(M.channel("log", { console = true }), io, io.time(), note)
        end
        local started = io.clock and io.clock()
        local files, lines = 0, 0
        for _, ch in ipairs(order) do
            if ch.dirty then write(ch, io); files = files + 1 end
            lines = lines + printConsole(ch, io)
        end
        lastFlushAt = io.time()
        local ms = started and io.clock() - started
        if ms and ms >= M.SLOW_WRITE_MS then
            slowNote = string.format("the last write took %.1f ms for %d files and %d console lines", ms, files, lines)
        end
    end)
end

-- What each channel holds, for status and tests.
function M.status()
    local out = { session = session, channels = {} }
    for _, ch in ipairs(order) do
        out.channels[ch.name] = { file = ch.file(), part = ch.part, lines = #ch.lines, bytes = ch.bytes,
            dirty = ch.dirty, repeats = ch.run and ch.run.count or 0 }
    end
    return out
end

-- Tests start from a clean slate.
function M.reset()
    session, channels, order = nil, {}, {}
    pending, pendingSince, lastFlushAt, slowNote = false, nil, -math.huge, nil
end

-- A state change (a save loaded, the game left) ends the runs and writes what is pending: the Lua
-- state may be gone after it.
pcall(function() Ext.Events.GameStateChanged:Subscribe(function() M.flush(true) end) end)

return M
