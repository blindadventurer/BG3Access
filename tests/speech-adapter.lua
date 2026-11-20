local root = assert(arg[1])
_P = function() end
local calls, errors, logs = {}, 0, {}
Ext = {
    Speech = { Speak = function(text, interrupt)
        calls[#calls + 1] = {text, interrupt}
        return true
    end },
    Utils = { PrintError = function() errors = errors + 1 end,
        Print = function(line) logs[#logs + 1] = line end,
        MonotonicTime = function() return 12345 end },
    IO = { SaveFile = function() error("Speech must not write to disk") end },
}
local menu = assert(loadfile(root .. "/lua/a11y-menu.lua"))()
assert(menu.unmarkup('<LSTag Tooltip="Test">Words</LSTag><br>More...') == 'Words. More…')
assert(menu.unmarkup(nil) == nil and menu.unmarkup('<LSTag></LSTag>') == nil)
assert(menu.unmarkup('Shadowheart: *Inspect the tank.*') == 'Shadowheart: Inspect the tank.')
assert(menu.say(nil) == nil and menu.say("") == nil and #calls == 0)
assert(menu.say("Hello") == 1 and calls[1][2] == true)
assert(menu.say("Привет", false) == 2 and calls[2][1] == "Привет" and calls[2][2] == false)
assert(#logs == 2 and logs[2]:find('accepted=true interrupt=false text="Привет"', 1, true))
assert(logs[1]:find("t=12345 request=1", 1, true))
Ext.Speech.Speak = function() return false end
assert(menu.say("rejected") == nil and menu.seq == 2)
assert(logs[3]:find('accepted=false interrupt=true text="rejected"', 1, true))
Ext.Speech.Speak = function() error("native error") end
assert(menu.say("exception") == nil and menu.seq == 2)
assert(logs[4]:find("native error", 1, true))
Ext.Speech = nil
assert(menu.say("missing") == nil and menu.say("missing again") == nil and errors == 1)
assert(#logs == 6 and logs[6]:find("native speech unavailable", 1, true))
Ext.Speech = { Speak = function() return true end }
assert(menu.say('line 1\nline "2"') == 3)
assert(not logs[7]:find("\n", 1, true) and logs[7]:find('line 1\\nline \\"2\\"', 1, true))
Ext.Utils.Print = function() error("log failure") end
assert(menu.say("still queued") == 4, "diagnostic logging cannot break speech submission")
assert(loadfile(root .. "/BG3Access/Mods/BG3Access/ScriptExtender/Lua/BootstrapClient.lua"))
print("Native Lua adapter and bootstrap syntax passed")
