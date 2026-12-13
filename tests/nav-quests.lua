-- The quest store is kept per playthrough (2026-12-13): a quest heard in one save must not be
-- spoken after loading another. Keyed by the party's avatar; before the avatar exists, what is
-- heard waits in memory and goes into that playthrough's file.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
_P = function() end
local files, avatars = {}, {}
Ext = {
    IO = { LoadFile = function(path) return files[path] end, SaveFile = function(path, text) files[path] = text end },
    Utils = { MonotonicTime = function() return 0 end },
    Json = {},
    Entity = { GetAllEntitiesWithComponent = function(name)
        if name ~= "Avatar" then return {} end
        local out = {}
        for _, id in ipairs(avatars) do out[#out + 1] = { Uuid = { EntityUuid = id } } end
        return out
    end },
}
-- A tiny JSON stand-in: the store only needs its own tables back.
local saved = {}
Ext.Json.Stringify = function(t) local k = "#" .. tostring(#saved + 1); saved[k] = t; return k end
Ext.Json.Parse = function(s) return saved[s] end
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()

local function fresh() nav.questStore = nil end
local function file(id) return "A11y/quests-" .. id .. ".json" end

-- A Trials save's hero hears Gale's objective.
avatars = { "bbbb" }
fresh()
local s = nav.questStoreLoad()
s.quests.ORI_Avatar_Gale = { title = "Gale", tasks = { { handle = "hgale", text = "far ahead" } } }
s.last = "ORI_Avatar_Gale"
nav.questStoreSave()
check(files[file("bbbb")] ~= nil, "the playthrough's own file is written")
check(files["A11y/quest_state.json"] == nil, "the old shared file is not written")

-- The story save loads: another hero, nothing of the other playthrough.
avatars = { "aaaa" }
fresh()
check(nav.questRecall() == nil, "another playthrough remembers no quest of the first")
check(next(nav.questStoreLoad().quests) == nil, "its store is empty")

-- Back to the first save: its quest is still there.
avatars = { "bbbb" }
fresh()
local q = nav.questStoreLoad().quests.ORI_Avatar_Gale
check(q and q.tasks[1].handle == "hgale", "the first playthrough keeps its quest")

-- A load still building the party: heard in memory, then filed under the hero once known.
avatars = {}
fresh()
local early = nav.questStoreLoad()
check(early.file == nil, "no avatar yet: memory only")
early.quests.TUT_Escape = { title = "Escape", tasks = { { handle = "hesc", text = "escape" } } }
early.last = "TUT_Escape"
nav.questStoreSave()
check(files[file("cccc")] == nil, "nothing is written before the avatar is known")
avatars = { "cccc", "dddd" }
local later = nav.questStoreLoad()
check(later.file == file("cccc"), "the lowest avatar UUID names the file")
check(later.quests.TUT_Escape ~= nil and later.last == "TUT_Escape", "what was heard early is kept")
check(files[file("cccc")] ~= nil, "and written to the playthrough's file")
print("Nav quests: " .. checks .. " quest store checks passed")
