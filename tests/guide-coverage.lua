-- tools/guide-coverage.lua over a small made-up journal.
local root = assert(arg[1])
local G = assert(loadfile(root .. "/tools/guide-coverage.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end

local qd = {
    q = { ESC = { "hEsc", "MainQuest" }, RES = { "hRes", "Crashside" }, SIDE = { "hSide", "Crashside" },
        LATE = { "hLate", "Shadowcurse" }, SECRET = { "hSecret", "Act1_HiddenBoosters" } },
    cat = { MainQuest = { 10, "hMain" }, Crashside = { 3, "hCrash" }, Shadowcurse = { 7, "hShadow" },
        Act1_HiddenBoosters = { 0, "hHidden" } },
    obj = {
        ESC_Reach = { "ESC", "hReach", "HelmMk" },
        ESC_COMPLETION = { "ESC", nil },
        RES_Free = { "RES", "hFree" },
        RES_Talk = { "RES", "hTalk" },
        SIDE_Find = { "SIDE", "hFind" },          -- no marker: its act comes from its section
        LATE_Go = { "LATE", "hGo", "LateMk" },
        SECRET_Do = { "SECRET", "hDo" },
    },
    mk = { HelmMk = { { "TUT_Avernus_C", "Item", "helm", "hHelm" } }, LateMk = { { "SCL_Main_A", "Item", "x", "hX" } } },
    steps = { RES = { { "FoundRune", "hs1", "RES_Free" }, { "Killed", "hs2", "RES_Talk" } } },
}
local qt = { t = { rune = { { "RES", "FoundRune", "take" } }, guard = { { "RES", "Killed", "defeat" } } } }
local texts = { hEsc = "Escape the Nautiloid", hRes = "Rescue the Captive", hSide = "Side Errand", hLate = "Later Quest",
    hReach = "Reach the helm", hFree = "Free her", hTalk = "Talk to her", hFind = "Find it", hMain = "Main Quest",
    hCrash = "Crash Site" }

local r = G.analyze(qd, qt, texts)
local byId = {}
for _, q in ipairs(r.quests) do byId[q.id] = q end
check(byId.ESC.act == 1 and byId.LATE.act == 2, "a quest's act comes from its markers' levels")
check(byId.RES.act == nil or byId.RES.actFrom ~= "markers", "a quest with no marker does not claim one")
check(#byId.ESC.objectives == 1 and byId.ESC.objectives[1].source == "marker", "the completion step is not an objective; a marker covers")
local free, talk
for _, o in ipairs(byId.RES.objectives) do if o.id == "RES_Free" then free = o else talk = o end end
check(free.source == "script" and talk.source == "none" and talk.defeatOnly == 1,
    "a script object covers its objective; a defeat step does not")
check(byId.SECRET.hidden and r.acts[1].quests >= 1, "hidden booster quests are marked and left out of the totals")
check(r.quests[1].id == "ESC", "the main quest comes first")

local cmp = G.compare(r, { { area = "Prologue", title = "Escape the Nautiloid" }, { area = "Main", title = "Rescuing the Captive" },
    { area = "Main", title = "Nothing Like It" }, { area = "Main", title = "Odd Name", journal = "Side Errand" } })
check(#cmp.matched == 3 and #cmp.missing == 1 and cmp.missing[1].title == "Nothing Like It",
    "titles match exactly, by a close wording, or by the journal title given")
local near, alias
for _, m in ipairs(cmp.matched) do
    if m.near then near = m end
    if m.alias then alias = m end
end
check(near and near.quests[1].id == "RES" and alias and alias.quests[1].id == "SIDE", "close and alias matches are told apart")

local md = G.render(r, cmp, "now")
check(md:find("For Claude only", 1, true) and md:find("Act 1:", 1, true) and md:find("Talk to her (RES_Talk, defeat steps only)", 1, true),
    "the report warns it holds the story and lists the blind objective with its reason")
check(md:find("Nothing Like It (IGN's own page title", 1, true) and md:find("(close title)", 1, true),
    "the IGN section lists what is missing and how the rest matched")
check(not md:find("Do (SECRET_Do", 1, true), "a hidden quest's objectives are not listed")

local fh = assert(io.open(root .. "/build/native/guide-coverage-texts.xml", "wb"))
fh:write('<content contentuid="hEsc" version="1">Escape &amp; Run</content>\n<content contentuid="hOther" version="1">x</content>\n')
fh:close()
local read = G.readTexts(root .. "/build/native/guide-coverage-texts.xml", { hEsc = true })
check(read.hEsc == "Escape & Run" and read.hOther == nil, "texts are read for the wanted handles only, entities decoded")
os.remove(root .. "/build/native/guide-coverage-texts.xml")

print("Guide coverage: " .. checks .. " checks passed")
