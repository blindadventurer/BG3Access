local root = assert(arg[1])
_P = function() end
local calls, errors = {}, 0
Ext = {
    Speech = { Speak = function(text, interrupt)
        calls[#calls + 1] = {text, interrupt}
        return true
    end },
    Utils = { PrintError = function() errors = errors + 1 end },
    IO = { SaveFile = function() error("Speech must not write to disk") end },
}
local menu = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
assert(menu.say(nil) == nil and menu.say("") == nil and #calls == 0)
assert(menu.say("Hello") == 1 and calls[1][2] == true)
assert(menu.say("Привет", false) == 2 and calls[2][1] == "Привет" and calls[2][2] == false)
Ext.Speech.Speak = function() return false end
assert(menu.say("rejected") == nil and menu.seq == 2)
Ext.Speech.Speak = function() error("native error") end
assert(menu.say("exception") == nil and menu.seq == 2)
Ext.Speech = nil
assert(menu.say("missing") == nil and menu.say("missing again") == nil and errors == 1)
assert(loadfile(root .. "/BG3Access/Mods/BG3Access/ScriptExtender/Lua/BootstrapClient.lua"))
print("Native Lua adapter and bootstrap syntax passed")
