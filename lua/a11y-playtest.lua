-- The live test's journal (2026-11-30): what happened while the player played, so that after a
-- session Claude reads one file instead of asking the player what went wrong.
--
-- One JSON object per line in Script Extender/A11y/playtest-<date>.jsonl (a day's sessions go
-- into the same file; past MAX_BYTES a new part starts, playtest-<date>-2.jsonl and so on).
-- tools/playtest-report.ps1 turns the files into docs/playtest-report.md.
--
-- What is recorded, by kind:
--   screen    a graph screen attached or let go (screen, reason)
--   activate  Enter on a row and whether the game took it (screen, key, label, ok)
--   tooltip   Space on a row and whether a tooltip was found (screen, key, label, found)
--   walk      a walk to a target began (target, kind, route: reached / noRoute / blocked)
--   arrive    how it ended (target, result: arrived / stopped / timeout, left = metres)
--   level     the party entered another level (scene)
--   objective a quest's current objective changed (quest, objective)
--   error     a Lua error a module caught (where, message)
--
-- Writing: Ext.IO has no append, so the file is rewritten from memory, at most every
-- FLUSH_SECONDS and only when something new came in. Nothing here may fail the caller: every
-- entry point is wrapped in pcall.
local M = {}
M.MAX_BYTES = 400 * 1024
M.MAX_LINES = 4000
M.FLUSH_SECONDS = 10
M.FOLDER = "A11y/"

-- Injected for tests; the game's own functions otherwise.
M.io = nil
local function io()
    if M.io then return M.io end
    return {
        load = function(path) return Ext.IO.LoadFile(path) end,
        save = function(path, text) Ext.IO.SaveFile(path, text) end,
        encode = function(value) return Ext.Json.Stringify(value, { Beautify = false }) end,
        time = function() return Ext.Utils.MonotonicTime() / 1000 end,
        date = function() return os.date("%Y-%m-%d") end,
        clock = function() return os.date("%H:%M:%S") end,
        subscribe = function(fn) return Ext.Events.Tick:Subscribe(fn) end,
        unsubscribe = function(id) Ext.Events.Tick:Unsubscribe(id) end,
    }
end

local state -- { path, part, date, prefix, lines, bytes, dirty, savedAt }

local function fileName(date, part)
    if part <= 1 then return M.FOLDER .. "playtest-" .. date .. ".jsonl" end
    return M.FOLDER .. "playtest-" .. date .. "-" .. part .. ".jsonl"
end

-- The file of today with room left in it, read back so a new session appends.
local function open(port)
    local okDate, date = pcall(port.date)
    if not okDate or type(date) ~= "string" or date == "" then date = "session" end
    local part = 1
    while true do
        local path = fileName(date, part)
        local ok, text = pcall(port.load, path)
        text = ok and type(text) == "string" and text or ""
        if #text < M.MAX_BYTES then
            if text ~= "" and text:sub(-1) ~= "\n" then text = text .. "\n" end
            -- savedAt in the past: the session's first event is written at once.
            return { path = path, part = part, date = date, prefix = text, lines = {}, bytes = #text,
                dirty = false, savedAt = -math.huge }
        end
        part = part + 1
        if part > 99 then return nil end
    end
end

function M.flush(force)
    local ok, err = pcall(function()
        if not state or not state.dirty then return end
        local port = io()
        if not force and port.time() - state.savedAt < M.FLUSH_SECONDS then return end
        port.save(state.path, state.prefix .. table.concat(state.lines))
        state.dirty = false; state.savedAt = port.time()
    end)
    return ok, err
end

-- The subscription is kept in a global: a hot reload makes a new module whose M.ticking is unset,
-- and each reload had left one more flush running every frame (seen live, 2026-12-13).
local function ensureTick(port)
    if M.ticking or not port.subscribe then return end
    M.ticking = true
    if _G.A11Y_PLAYTEST_TICK ~= nil and port.unsubscribe then pcall(port.unsubscribe, _G.A11Y_PLAYTEST_TICK) end
    local ok, id = pcall(port.subscribe, function() M.flush(false) end)
    _G.A11Y_PLAYTEST_TICK = ok and id or nil
end

local function plain(value)
    local kind = type(value)
    if kind == "string" or kind == "number" or kind == "boolean" then return value end
    if value == nil then return nil end
    return tostring(value)
end

--- Record one event. detail: a flat table of strings, numbers and booleans.
function M.record(kind, detail)
    local ok = pcall(function()
        local port = io()
        if not state then
            -- The module before a hot reload still holds up to FLUSH_SECONDS of lines: saved
            -- first, so the file read back here has them.
            local previous = _G.A11Y_PLAYTEST_FLUSH
            if previous and previous ~= M.flush then pcall(previous, true) end
            _G.A11Y_PLAYTEST_FLUSH = M.flush
            state = open(port); ensureTick(port)
        end
        if not state then return end
        local entry = { kind = tostring(kind) }
        -- The game's Lua has no os.date (live 2026-11-30: the file came out playtest-session with no
        -- times), so the time falls back to seconds since the game started.
        local okClock, stamp = pcall(port.clock)
        if not okClock or type(stamp) ~= "string" then
            local okTime, now = pcall(port.time)
            stamp = okTime and type(now) == "number" and ("t+" .. math.floor(now) .. "s") or nil
        end
        entry.at = stamp
        if type(detail) == "table" then
            for k, v in pairs(detail) do
                if type(k) == "string" and k ~= "kind" and k ~= "at" then
                    local value = plain(v)
                    -- Long messages (a Lua error with its trace) are cut: the start says what.
                    if type(value) == "string" and #value > 300 then value = value:sub(1, 300) end
                    entry[k] = value
                end
            end
        end
        local line = port.encode(entry) .. "\n"
        if state.bytes + #line > M.MAX_BYTES or #state.lines >= M.MAX_LINES then
            M.flush(true)
            local nextPart = state.part + 1
            state = { path = fileName(state.date, nextPart), part = nextPart, date = state.date, prefix = "",
                lines = {}, bytes = 0, dirty = false, savedAt = port.time() }
        end
        state.lines[#state.lines + 1] = line
        state.bytes = state.bytes + #line
        state.dirty = true
        M.flush(false)
    end)
    return ok
end

function M.error(where, message)
    return M.record("error", { where = where, message = tostring(message) })
end

-- What is pending, for status and tests.
function M.status()
    return { path = state and state.path, lines = state and #state.lines or 0, bytes = state and state.bytes or 0,
        dirty = state and state.dirty or false }
end

-- Tests start from a clean slate.
function M.reset() state = nil; M.ticking = false end

return M
