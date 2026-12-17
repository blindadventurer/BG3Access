local root = assert(arg[1])
local Fixture = assert(loadfile(root .. "/tests/localization-fixture.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local reads = 0
Ext = { IO = { LoadFile = function() reads = reads + 1; return "ru" end } }
local language, repository = Fixture.install(root, "English")
check(language.t("NoTooltip", "No tooltip") == "No tooltip", "native English text")
check(language.t("MissingResource", "Still usable") == "Still usable", "native missing-resource fallback")
check(language.set == nil and language.forced == nil and reads == 0, "no private language override or language-file reads")
local h = "hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f"
language, repository = Fixture.install(root, "Russian", { [h] = "Сила" })
check(language.t("NoTooltip", "No tooltip") == "Подсказки нет", "native Russian text")
check(language.t(h, "Strength") == "Сила", "original game handle passes through")
language, repository = Fixture.install(root, "Russian", { [h] = "Сила", he49c8d7b6c5c4288b3e0ab938aaa92d3be73 = "Мгновенное усилие" })
check(language.t("he49c8d7b6c5c4288b3e0ab938aaa92d3be73", "x") == "Мгновенное усилие", "a mod's own handle shape passes through")
check(language.isHandle(h) and language.isHandle("h34aaa6ab55ac49d38f3b1d093710e717g997") and language.isHandle(h .. ";2")
    and not language.isHandle("headache") and not language.isHandle("NoTooltip") and not language.isHandle(nil),
    "handles are told by their letters and length, not by Larian's shape alone")
for _, example in ipairs({ { 0, "0 строк" }, { 1, "1 строка" }, { 2, "2 строки" },
    { 4, "4 строки" }, { 5, "5 строк" }, { 11, "11 строк" }, { 21, "21 строка" },
    { 22, "22 строки" }, { 111, "111 строк" } }) do
    check(language.plural(example[1], "Line", "line") == example[2], "Russian count grammar " .. example[1])
end
check(language.plural(2, "Character", "character") == "2 символа", "text character count keeps its meaning")
check(language.months()[2] == "февраля" and language.decimal() == "," and language.dice() == "к", "native formatting vocabulary")
check(language.f("Text0fM", "%.0f m", 11.6) == "12 м", "numeric argument formatting retained")
repository.BG3AccessSentenceTest = "[2] перед [1]"
check(language.f("SentenceTest", "%s before %s", "100% [2]", "Б") == "Б перед 100% [2]", "argument reordering and inserted text stay literal")
repository.BG3AccessRepeatedTest = "[1] и [1]"
check(language.f("RepeatedTest", "%s", "А") == "А и А", "numbered argument can be repeated")
check(select("#", language.f("RepeatedTest", "%s", "А")) == 1, "formatter returns one spoken string")
check(language.f("MissingFormat", "%.1f %s, 100%%", 1.25, "foo") == "1.2 foo, 100%", "missing formatted resource remains readable")
do
    local staged = '<contentList>\n  <content contentuid="BG3AccessNoTooltip" version="1">Новый &amp; текст</content>\n'
        .. '  <content contentuid="BG3AccessBodyFemale" version="1">' .. repository.BG3AccessBodyFemale .. '</content>\n'
        .. '  <content contentuid="hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f" version="1">чужое</content>\n</contentList>'
    local paths, savedIO = {}, Ext.IO
    Ext.IO = { LoadFile = function(path) paths[#paths + 1] = path; return staged end }
    Ext.Loca.UpdateTranslatedString = function(handle, text) repository[handle] = text; return true end
    local changed, total, used = language.loadOverrides()
    check(changed == 1 and total == 2 and used == "Russian", "live reload writes only changed mod handles")
    check(paths[1] == "A11y/Localization/Russian/bg3access.xml", "live reload reads the game's language from the staged copy")
    check(language.t("NoTooltip", "No tooltip") == "Новый & текст", "live reload text is decoded and heard at once")
    check(repository.hc8c67074g3c19g44d1g8b7bg9e5a8d06d87f == nil, "live reload never touches game-owned handles")
    Ext.IO = { LoadFile = function() return nil end }
    check(language.loadOverrides() == nil, "missing staged files leave the repository alone")
    Ext.IO = savedIO; Ext.Loca.UpdateTranslatedString = nil
end
Ext.Loca.GetTranslatedString = function() error("repository unavailable") end
check(language.t("NoTooltip", "No tooltip") == "No tooltip", "repository error falls back")
Ext.Loca.GetTranslatedString = function(handle) return handle end
check(language.t("NoTooltip", "No tooltip") == "No tooltip", "unresolved handle is not spoken")
language = Fixture.install(root, "English")
check(language.keyboardLayout() == "qwerty" and language.keyLabel("CTRL + Z") == "CTRL + Z", "English keys keep the QWERTY names")
check(language.plural(1, "Entry", "entry") == "1 entry" and language.plural(2, "Entry", "entry") == "2 entries", "English irregular noun from native resource")
language = Fixture.install(root, "Russian", assert(loadfile(root .. "/tests/localization-game-fixture.lua"))())
_P = function() end
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
local pad = assert(loadfile(root .. "/lua/a11y-pad.lua"))()
local damage = pad.damageWords("DealDamage(3d4+3,Force)")
local halfDamage = pad.damageWords("DealDamage(3d4+3/2,Force)")
check(damage and damage:find("3к4+3", 1, true) and not damage:find("[1]", 1, true), "spell damage sentence substitutes its native argument")
check(halfDamage and halfDamage:find("3к4+3", 1, true) and not halfDamage:find("[1]", 1, true), "half damage selects a complete native sentence")
Ext.Navigation = { ActAt = function() return false end }
Ext.Utils.MonotonicTime = function() return 1000 end
Ext.Json = { Stringify = function() return "fixture" end }
Ext.IO.SaveFile = function() end
local worldHost = assert(loadfile(root .. "/lua/a11y-world-host.lua"))().new()
worldHost.scene = "fixture"
local actor = { context = "fixture", id = "actor", entity = {}, position = { 0, 0, 0 } }
local moved, moveReason = worldHost.act(actor, { 0, 0, 1 }, nil, true)
local interacted, interactionReason = worldHost.act(actor, { 0, 0, 1 }, nil, false)
check(not moved and moveReason == "Движение недоступно", "movement rejection returned to speech uses native Russian text")
check(not interacted and interactionReason == "Взаимодействие недоступно", "interaction rejection returned to speech uses native Russian text")
-- Polish keeps the singular for one alone, and its landmark stems leave look-alike words out.
language = Fixture.install(root, "Polish")
for _, example in ipairs({ { 0, "0 wierszy" }, { 1, "1 wiersz" }, { 2, "2 wiersze" }, { 4, "4 wiersze" },
    { 5, "5 wierszy" }, { 12, "12 wierszy" }, { 21, "21 wierszy" }, { 22, "22 wiersze" }, { 112, "112 wierszy" } }) do
    check(language.plural(example[1], "Line", "line") == example[2], "Polish count grammar " .. example[1])
end
check(language.months() == nil and language.decimal() == "," and language.dice() == "k", "Polish formatting vocabulary")
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
local nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()
for _, name in ipairs({ "Drewniane drzwi", "Ukryta skrzynka", "Kręte schody", "Magiczna wieża", "Żelazna brama",
    "Dźwignia", "Kapliczka Helma", "Stos beczek oleju" }) do
    check(nav.isLandmark(name), "Polish landmark " .. name)
end
for _, name in ipairs({ "Odśwież", "Świeża mogiła", "Trudne Wschody Słońca", "Talerz babeczek",
    "Strażnik Inocente Bramm", "Hostel Nortale" }) do
    check(not nav.isLandmark(name), "Polish look-alike " .. name)
end
-- French keeps the singular for zero too, and its whole-word stems leave look-alike words out.
language = Fixture.install(root, "French")
for _, example in ipairs({ { 0, "0 ligne" }, { 1, "1 ligne" }, { 2, "2 lignes" }, { 21, "21 lignes" } }) do
    check(language.plural(example[1], "Line", "line") == example[2], "French count grammar " .. example[1])
end
check(language.months() == nil and language.decimal() == "," and language.dice() == "d", "French formatting vocabulary")
A11y = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
nav = assert(loadfile(root .. "/lua/a11y-nav.lua"))()
for _, name in ipairs({ "Porte en bois", "Coffre orné", "Escalier en colimaçon", "Échelle de corde", "Levier",
    "Vieux tombeau", "Feu de camp", "Trappes du cellier", "Porte de la Porte de Baldur" }) do
    check(nav.isLandmark(name), "French landmark " .. name)
end
for _, name in ipairs({ "Portefeuille", "Tournesol", "Campagnol", "Caissette", "Emporte-pièce", "Autour du feu",
    "Porte de Baldur", "Carte de la Porte de Baldur", "Garde de la Porte de Baldur" }) do
    check(not nav.isLandmark(name), "French look-alike " .. name)
end
-- Keys are said as printed on the keyboard: French takes AZERTY by default, and the setting wins.
check(language.keyboardLayout() == "azerty", "French keys default to AZERTY")
check(language.keyLabel("CTRL + Z") == "CTRL + W" and language.keyLabel("Shift+;") == "Shift+M"
    and language.keyLabel("CTRL + C") == "CTRL + C", "a game key label as printed on AZERTY: " .. language.keyLabel("CTRL + Z"))
check(language.keyName("SEMICOLON") == "M" and language.keyName("M") == "," and language.keyName("B") == "B",
    "the mod's own key names as printed on AZERTY")
language.layout = "qwerty"
check(language.keyLabel("CTRL + Z") == "CTRL + Z" and language.keyName("SEMICOLON") == "SEMICOLON", "the QWERTY setting keeps the game's names")
language.layout = "qwertz"
check(language.keyLabel("CTRL + Z") == "CTRL + Y", "QWERTZ swaps Y and Z")
language.layout = "auto"
-- All executable source files are parsed using the same Lua dialect as SE.
local pipe = assert(io.popen('cmd /c dir /b "' .. root:gsub("/", "\\") .. '\\lua\\*.lua"'))
local parsed = 0
for path in pipe:lines() do
    check(loadfile(root .. "/lua/" .. path) ~= nil, "parse " .. path)
    parsed = parsed + 1
end
pipe:close()
check(parsed > 20, "parser enumerates the source modules")
for _, name in ipairs({ "BootstrapClient", "BootstrapServer" }) do
    check(loadfile(root .. "/BG3Access/Mods/BG3Access/ScriptExtender/Lua/" .. name .. ".lua") ~= nil, "parse " .. name)
end
print(checks .. " native localization, grammar, formatting, fallback and parser checks passed")
