-- BG3 owns translated text and language selection. Mod messages use stable
-- BG3Access<identifier> handles from Mods/BG3Access/Localization/<Language>.
-- English at a call site is only the native API's missing-resource fallback.
-- Game-owned strings retain their original handles and rendered UI arguments.
local M = {}
M.BUILD = "native localization 2026-09-30"
local function soft(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
end

-- Read the game's language only for grammar and recognition of legacy captions.
-- This does not select translations; GetTranslatedString uses the game repository.
local CODES = { English = "en", Russian = "ru", German = "de", French = "fr",
    Italian = "it", Spanish = "es", LatamSpanish = "es", Polish = "pl",
    Portuguese = "pt", BrazilianPortuguese = "pt", Turkish = "tr", Ukrainian = "uk",
    Chinese = "zh", ChineseTraditional = "zh", Japanese = "ja", Korean = "ko" }
function M.detect()
    local switches = soft(function() return Ext.Utils.GetGlobalSwitches() end)
    M.language = switches and soft(function() return tostring(switches.Language) end) or nil
    M.lang = CODES[M.language] or "en"
    return M.lang
end

-- A localization handle, as the game stores a name it has not rendered. Larian's own are
-- "h" + 8 hex + "g" + 4 + "g" + 4 + "g" + 4 + "g" + 12; mods make their own shapes of hex and
-- g ("he49c8d7b6c5c4288b3e0ab938aaa92d3be73", "h34aaa6ab55ac49d38f3b1d093710e717g997": a
-- class mod's skills were read out as these, issue #45, 2026-12-13). A stats DisplayName
-- may carry ";<version>".
local function isHandle(s)
    if type(s) ~= "string" then return false end
    local h = s:match("^(h[%xg]+);?%d*$")
    return h ~= nil and #h >= 24 and #h <= 48
end
M.isHandle = isHandle

function M.t(key, fallback)
    if type(key) ~= "string" then return fallback or key end
    local handle = isHandle(key) and key or ("BG3Access" .. key)
    local text = soft(function() return Ext.Loca.GetTranslatedString(handle, fallback) end)
    if type(text) == "string" and text ~= "" and text ~= handle then return text end
    return fallback or key
end

-- Native resources use numbered [1] arguments. Format each argument according to
-- the English fallback, then substitute once so translators can reorder arguments
-- and inserted game text containing '%' or '[2]' remains literal.
function M.f(key, fallback, ...)
    local values, formatted, index = table.pack(...), {}, 0
    local template = fallback:gsub("%%[-+ #0-9.]*[cdiouxXeEfgGqs%%]", function(spec)
        if spec == "%%" then return "%" end
        index = index + 1
        local value = values[index]
        formatted[index] = soft(string.format, spec, value) or tostring(value or "")
        return "[" .. index .. "]"
    end)
    for i = 1, values.n do formatted[i] = formatted[i] or tostring(values[i] or "") end
    local text = M.t(key, template):gsub("%[(%d+)%]", function(i)
        return formatted[tonumber(i)] or ("[" .. i .. "]")
    end)
    return text
end

-- Development hot reload of this mod's own native resources. tools/push-lua.ps1
-- copies Localization/<Language>/bg3access.xml under Script Extender/A11y and then
-- calls this, so changed wording is heard without restarting BG3. The game's
-- repository keeps these entries until it exits; the next launch reads the
-- installed pak or graft again, so `just install` still makes a change permanent.
-- Only BG3Access handles are written; game-owned handles are never touched.
local function decodeXml(s)
    return (s:gsub("&#x(%x+);", function(h) return utf8.char(tonumber(h, 16)) end)
        :gsub("&#(%d+);", function(d) return utf8.char(tonumber(d)) end)
        :gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
        :gsub("&apos;", "'"):gsub("&amp;", "&"))
end
function M.loadOverrides(language)
    language = language or M.language or (M.detect() and M.language)
    local function read(name)
        return soft(function() return Ext.IO.LoadFile("A11y/Localization/" .. name .. "/bg3access.xml") end)
    end
    local used, xml = language, language and read(language)
    if type(xml) ~= "string" or xml == "" then used, xml = "English", read("English") end
    if type(xml) ~= "string" or xml == "" then return nil, "no staged localization" end
    local changed, total = 0, 0
    for handle, raw in xml:gmatch('<content contentuid="(BG3Access[^"]+)" version="%d+">(.-)</content>') do
        total = total + 1
        local text = decodeXml(raw)
        local current = soft(function() return Ext.Loca.GetTranslatedString(handle) end)
        if current ~= text and soft(function() return Ext.Loca.UpdateTranslatedString(handle, text) end) then
            changed = changed + 1
        end
    end
    return changed, total, used
end

-- BG3 does not inflect arbitrary Lua counts. Only grammatical form selection
-- lives here; all count sentences and words live in native resources.
function M.plural(n, key, word)
    local form = n == 1 and "One" or "Many"
    if M.lang == "ru" or M.lang == "uk" then
        local last, hundred = n % 10, n % 100
        if last == 1 and hundred ~= 11 then form = "One"
        elseif last >= 2 and last <= 4 and (hundred < 12 or hundred > 14) then form = "Few"
        else form = "Many" end
    elseif M.lang == "pl" then
        -- Polish keeps the singular for one alone: 21 takes the same form as 5 ("21 tur").
        local last, hundred = n % 10, n % 100
        if n ~= 1 and last >= 2 and last <= 4 and (hundred < 12 or hundred > 14) then form = "Few" end
    elseif M.lang == "fr" then
        -- French keeps the singular for zero too ("0 tour").
        if n == 0 then form = "One" end
    end
    local fallback = n == 1 and word or (word .. "s")
    return M.f("Count" .. key .. form, "%s " .. fallback, n)
end


-- the game's own words -----------------------------------------------------------

--- Localisation handle -> the string the player is looking at.
local function loca(h)
    local t = soft(function() return Ext.Loca.GetTranslatedString(h) end)
    if type(t) == "string" and t ~= "" and t ~= h then return t end
    return nil
end
M.loca = loca

-- Strings the layer has to recognise coming *out* of the game.
--
-- `h` is a list of localisation handles, and it is the good case: the handle is the same in
-- every language, so the layer matches whatever the player sees. Several are listed where
-- the game has several strings that read the same in one language and differ in another
-- ("Продолжить" is Continue, Resume and Proceed), because these are used as sets to test
-- membership and a spare entry costs nothing.
--
-- `en`/`ru` are the fallback for the two places the game formats a string in code rather
-- than storing it, so there is no handle to point at.
--
-- The handles were read out of Data/Localization/{English,Russian}.pak on 2026-08-07 by
-- looking up the Russian strings this file used to hard-code.
M.GAME = {
    -- The options row that holds the control scheme, and the three values it offers. This is
    -- the load-bearing one: the layer puts the game back into controller mode by driving that
    -- row, and with the caption written in Russian it could not find the row at all on an
    -- English game.
    inputModeRow    = { h = { "h8fd300d1gebfdg4ccfg8f56g4a47bc3e434e" } },
    schemeAuto      = { h = { "habe6b14fge373g4d19g86c6g2f48faa77fed_0" }, en = { "Automatic" }, ru = { "Авто" }, de = { "Automatisch" },
                        pl = { "Automatycznie" }, fr = { "Automatique" } },
    schemeKeyboard  = { h = { "habe6b14fge373g4d19g86c6g2f48faa77fed_1" }, en = { "Keyboard only" }, ru = { "Клавиатура" }, de = { "Tastatur" },
                        pl = { "Tylko klawiatura" }, fr = { "Clavier uniquement", "Clavier" } },
    schemeController= { h = { "habe6b14fge373g4d19g86c6g2f48faa77fed_2",
                              "h8477d7d0gd300g4038g900cg9fba6ea3f776" },
                        en = { "Controller only", "Controller" }, ru = { "Контроллер" },
                        de = { "Controller" }, pl = { "Tylko kontroler", "Kontroler" },
                        fr = { "Manette uniquement", "Manette" } },

    -- The buttons under the dialogue box. The strict reading takes the line from
    -- `TextBodyContainer` and never sees these; this set is what keeps the broad fallback from
    -- welding "Continue" onto the end of every line the way it used to.
    dialogueButtons = { h = { "h560d086ag3144g4595g9129ge69f0383a226",   -- Continue
                              "h45db0d8cg465fg4c1dg8c21gc894286fa41e",   -- Continue
                              "hc1e4c45fg54e3g49c1ga0aeg88d0eed38ae6",   -- Continue
                              "h4fbbc7e3ge45ag4c5bga315ga0155b914856",   -- Resume
                              "hbd442b28g8fc5g4d34g9127g9ec0e917b9e7",   -- Proceed
                              "h566118f2g4237g40e5gbd6agfa6a91271470",   -- Skip
                              "hb69d777fge906g4ba6g876dg302f3160eeb8",   -- Skip
                              "ha8eafa85gec0eg4c43g9c5cg75c4d31ffddf",   -- Choose
                              "h04f38549g65b8g4b72g834eg87ee8863fdc5",   -- Select
                              "hd0c08193ga7f2g4a7eg8225g63748c7b3096",   -- Select
                              "he9e4a39fg8a5dg4ac5gacffgaea214260c69",   -- Dialogue History
                              "h300e48e5g689dg4133gbf34gd245a53eac06",   -- Stop Listening
                              "hfce3e682g151ag47b8g83a2ge40e0ac6594a",   -- Next
                              "h7513bcfbg14a8g4f1fgb54bgce0a03eb840f",   -- Next
                              "h1c1625b0gb1dcg4544gb7f3ga805c2bdb198" } },-- Next

    -- The label over the camp supply counter, which is a heading rather than a fact.
    supplies        = { h = { "h7708bf73ge1fcg40a0gbc51g5128c57ef782",
                              "he7ca760dg408bg4ea8gaebag6c549dd8b4e8",
                              "h766168e9g0dc0g4a96gb328g75ce30288397",
                              "h3de62923gbda0g42a1g8e55g7f98ceb3b95f",
                              "h0320a4c0g8539g4bc1g9c6bgb2f33eb48140",
                              "hde0eec15g0cacg4afcg8eefgb925961f6be0",
                              "h3cef439fg92cdg4b5bgb3fdg5fd5db63d33a" } },

    -- What that much food buys, which is the one line of the camp panel worth hearing whole.
    -- A root rather than a handle: the panel writes a sentence around the words, so what is
    -- wanted is the part of "Enough for a Long Rest" that stays put, matched in lower case.
    longRest        = { en = { "rest" }, ru = { "отдых" }, de = { "rast" }, pl = { "odpocz" }, fr = { "repos" } },
}

local resolved = {}

local function build(key)
    local spec = M.GAME[key]
    if spec == nil then return {}, {} end
    local list, set = {}, {}
    local function add(s)
        if type(s) == "string" and s ~= "" and not set[s] then
            set[s] = true
            list[#list + 1] = s
        end
    end
    for _, h in ipairs(spec.h or {}) do add(loca(h)) end
    for _, s in ipairs(spec[M.lang] or {}) do add(s) end
    -- The English is kept as a last resort in every language: a handle that fails to resolve
    -- leaves nothing at all to match on, and matching the English is better than matching
    -- nothing.
    if M.lang ~= "en" then for _, s in ipairs(spec.en or {}) do add(s) end end
    return list, set
end

--- The game's own string for something the layer has to recognise. The first one, for the
--- places that want a single caption to search for.
function M.g(key)
    local r = resolved[key]
    if r == nil then r = { build(key) } resolved[key] = r end
    return r[1][1]
end

--- All of them, as a set, for the places that ask "is this one of those".
function M.gset(key)
    local r = resolved[key]
    if r == nil then r = { build(key) } resolved[key] = r end
    return r[2]
end

-- Forget cached game captions when the module reloads.
function M.reset() resolved = {} end

-- what a language writes differently ---------------------------------------------

--- The names of the months, for turning a save's "31/7/2026" into something a voice reads.
---
--- Nil for a language we have no list for, and the caller leaves the date alone - which is
--- also what happens for every language but Russian, because the order of the numbers in that
--- string is the game's and we have only ever seen it written day-first. Reading "3/7" as the
--- third of July when the copy that wrote it meant the seventh of March would be a confident
--- lie, and the raw string is not bad to listen to.
function M.months()
    if M.lang ~= "ru" then return nil end
    local names = { "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December" }
    local result = {}
    for i, name in ipairs(names) do result[i] = M.t("Month" .. name, name) end
    return result
end
function M.decimal() return M.t("DecimalSeparator", ".") end
function M.dice() return M.t("DiceSeparator", "d") end

--- Things worth walking to, recognised by the name the game gives them.
---
--- Stems rather than words, stored without their first letter, because names arrive
--- capitalised and Lua's `lower()` does not touch anything outside ASCII. A language with no
--- list here loses the landmark category and nothing else; everything the game itself marks
--- on the map is still found, since that comes from the journal index and carries no words at
--- all.
M.LANDMARKS = {
    ru = {
        "вер",      -- дверь
        "орот",     -- ворота
        "юк",       -- люк
        "естниц",   -- лестница
        "ход",      -- вход, выход, проход
        "унду",     -- сундук
        "щик",      -- ящик
        "лтар",     -- алтарь
        "руг древн", -- круг древних знаков
        "уины",     -- руины
        "клеп",     -- склеп
        "ашня",     -- башня
        "ычаг",     -- рычаг
        "айник",    -- тайник
        "ортал",    -- портал
        "остер", "остёр",  -- костер
        "агерь",    -- лагерь
        "юк в",     -- люк в подвал
    },
    en = {
        "oor",      -- door
        "ate",      -- gate
        "atch",     -- hatch
        "adder",    -- ladder
        "tairs",    -- stairs
        "ntrance",  -- entrance
        "xit",      -- exit
        "hest",     -- chest
        "rate",     -- crate
        "arrel",    -- barrel
        "ltar",     -- altar
        "uins",     -- ruins
        "rypt",     -- crypt
        "omb",      -- tomb
        "ower",     -- tower
        "ever",     -- lever
        "utton",    -- button
        "ache",     -- cache
        "ortal",    -- portal
        "ampfire",  -- campfire
        "amp",      -- camp
        "ell",      -- well
        "hrine",    -- shrine
    },
    -- German puts the thing last in a compound, so "Holztür" and "Kellertreppe" are found by
    -- the same stem as the word alone. Creatures are tested against these too, and German
    -- hides short stems inside other words, so several are whole words in both cases: "ür" is
    -- also für and Fürst, "urm" Wurm, "turm" Sturm, "iste" Meister, "eiter" Begleiter, "nopf"
    -- Seelenopfer, "uke" Otilukes; "or" (Tor) is every Inquisitor. Hebel and Fass are left out,
    -- "ebel" being Nebel and "ass" Wasser. Checked against the game's German names on
    -- 2026-12-03. A gate the game flags as a door still counts.
    de = {
        "Tür", "tür",
        "Luke", "luke",
        "Leiter",
        "reppe",    -- Treppe
        "ingang",   -- Eingang
        "usgang",   -- Ausgang
        "ruhe",     -- Truhe
        "Kiste", "kiste",
        "ltar",     -- Altar
        "uine",     -- Ruine
        "ruft",     -- Gruft
        "Turm",
        "Knopf", "knopf",
        "chalter",  -- Schalter
        "ersteck",  -- Versteck
        "ortal",    -- Portal
        "agerfeuer", -- Lagerfeuer
        "ager",     -- Lager
        "runnen",   -- Brunnen
        "chrein",   -- Schrein
    },
    -- Polish inflects the noun, so a stem stops before the ending and the two-byte tail takes
    -- one ASCII letter or one Polish one ("Skrzynia", "Skrzynie", "skrzynią"). A stem that
    -- begins with a space is the start of a lower-case word, since the matcher finds a stem
    -- anywhere in the name: " wież" leaves out odśwież and świeża, " schod" Wschody and
    -- wschodni, " beczek" babeczek. "Bram" alone is also Bramm, a guard's name, so the capital
    -- forms are whole words. Wrota is the lower-case word only, the capital being every
    -- "Wrotach Baldura". Checked against the game's Polish names on 2026-12-10.
    pl = {
        "rzwi",     -- drzwi
        "Brama", "Bramy", "Bramie", "bram",
        "wrota",
        "Krata", "krata",
        "Właz", "właz",
        "rabin",    -- drabina
        "Schod", " schod",  -- schody
        "ejści",    -- wejście, zejście, przejście
        "yjści",    -- wyjście
        "krzyni", "krzyń", "krzynk",  -- skrzynia, skrzynka
        "Beczk", "beczk", " beczek",
        "łtarz",    -- ołtarz
        "Ruin", "ruin",
        "Krypt", "krypt",
        "robowiec", "robowc",  -- grobowiec
        "Wież", " wież",
        "źwigni",   -- dźwignia
        "rzycisk",  -- przycisk
        "ryjówk",   -- kryjówka
        "Skrytk", "skrytk",
        "Portal", "portal",
        "gnisk",    -- ognisko
        "bóz",      -- obóz
        "bozowisk", -- obozowisko
        "tudni",    -- studnia
        "aplic", "apliczk",  -- kaplica, kapliczka
    },
    -- French puts the thing first ("Porte en bois", "Coffre orné"), and a plural adds one
    -- letter. Short words hide inside others, so each is a whole word: the capital form begins
    -- a name, and the lower-case one starts with a space for a word further in (" tour" leaves
    -- out autour, " porte" emporte). "Porte" is also every "Porte de Baldur", the city: see
    -- LANDMARK_EXCLUDED below.
    fr = {
        "Porte", " porte",
        "Portail", " portail",
        "Grille", " grille",
        "Trappe", " trappe",
        "Échelle", " échelle",
        "Escalier", " escalier",
        "Entrée", " entrée",
        "Sortie", " sortie",
        "Coffre", " coffre",
        "Caisse", " caisse",
        "Tonneau", " tonneau",
        "Autel", " autel",
        "Ruine", " ruine",
        "Crypte", " crypte",
        "Tombe", " tombe",
        "Tombeau", " tombeau",
        "Tour", " tour",
        "Levier", " levier",
        "Bouton", " bouton",
        "Cachette", " cachette",
        "Feu de camp", " feu de camp",
        "Campement", " campement",
        "Camp", " camp",
        "Puits", " puits",
        "Sanctuaire", " sanctuaire",
        "Chapelle", " chapelle",
    },
}

function M.landmarks() return M.LANDMARKS[M.lang] end

-- Phrases that carry a landmark stem without being one: the French name of the city, "Porte
-- de Baldur", would otherwise make every item, person and place named after it a door. They
-- are cut out of a name before the stems are tried, so a real door elsewhere in it still counts.
M.LANDMARK_EXCLUDED = {
    fr = { "Porte de Baldur" },
}

function M.landmarkExclusions() return M.LANDMARK_EXCLUDED[M.lang] end

-- The tail a stem may carry before it stops being the same word. In Russian that is a case
-- ending - two Cyrillic letters, four bytes, enough for "двери" and not for "рюкзак". English
-- inflects less and the stems are longer, so one byte of plural is all that is wanted, and a
-- longer tail would let "doorway" answer for "door".
M.STEM_TAIL = { ru = 4, en = 2, de = 2, pl = 2, fr = 2 }

function M.stemTail() return M.STEM_TAIL[M.lang] or 2 end

-- keyboard layouts ------------------------------------------------------------------

-- The game and the mod take keys by their place on the keyboard (SDL scancodes) and name them
-- by the QWERTY letter at that place, so on an AZERTY keyboard the game's "CTRL + Z" is the key
-- printed W (heard 2026-12-16: jump is Ctrl+W there). Key names are said as printed on the
-- player's keyboard: `names` maps the mod's own key names, `printed` a key as the game writes it.
M.LAYOUTS = {
    azerty = {
        names = { A = "Q", Q = "A", W = "Z", Z = "W", M = ",", SEMICOLON = "M", COMMA = ";",
            PERIOD = ":", SLASH = "!", APOSTROPHE = "ù", LEFTBRACKET = "^", RIGHTBRACKET = "$", MINUS = ")" },
        printed = { A = "Q", Q = "A", W = "Z", Z = "W", M = ",", [";"] = "M", [","] = ";",
            ["."] = ":", ["/"] = "!", ["'"] = "ù", ["["] = "^", ["]"] = "$" },
    },
    qwertz = {
        names = { Y = "Z", Z = "Y", SEMICOLON = "Ö", APOSTROPHE = "Ä", LEFTBRACKET = "Ü", MINUS = "ß" },
        printed = { Y = "Z", Z = "Y", [";"] = "Ö", ["'"] = "Ä", ["["] = "Ü" },
    },
}
-- The layout setting (Ctrl+Shift+M, navigation); "auto" takes the usual one for the language.
M.layout = "auto"
function M.keyboardLayout()
    if M.LAYOUTS[M.layout] or M.layout == "qwerty" then return M.layout end
    if M.lang == "fr" then return "azerty" elseif M.lang == "de" then return "qwertz" end
    return "qwerty"
end

-- One of the mod's key names (a11y-world-keys: "Z", "SEMICOLON") as printed on the keyboard.
function M.keyName(name)
    local layout = M.LAYOUTS[M.keyboardLayout()]
    return layout and layout.names[name] or name
end

-- A whole key label as the game writes it ("CTRL + Z", "Shift+;"): every single-key part of it.
function M.keyLabel(label)
    local layout = M.LAYOUTS[M.keyboardLayout()]
    if type(label) ~= "string" or not layout then return label end
    return (label:gsub("[^%s%+]+", function(part)
        return #part == 1 and layout.printed[part:upper()] or part
    end))
end

M.detect()

return M
