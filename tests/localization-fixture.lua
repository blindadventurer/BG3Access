-- A simulated native repository built from the shipped XML, without selecting
-- a language in the production localization helper.
local M = {}
local function decode(s)
    return (s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
        :gsub("&apos;", "'"):gsub("&amp;", "&"))
end
function M.read(root, language)
    local path = root .. "/BG3Access/Mods/BG3Access/Localization/" .. language .. "/bg3access.xml"
    local file = assert(io.open(path, "rb")); local xml = file:read("*a"); file:close()
    local result = {}
    for handle, text in xml:gmatch('<content contentuid="([^"]+)" version="%d+">(.-)</content>') do
        assert(result[handle] == nil, "duplicate resource " .. handle)
        result[handle] = decode(text)
    end
    return result
end
function M.install(root, language, vanilla)
    local resources = M.read(root, language)
    Ext = Ext or {}; Ext.Utils = Ext.Utils or {}; Ext.Loca = Ext.Loca or {}
    Ext.Utils.GetGlobalSwitches = function() return { Language = language } end
    Ext.Loca.GetTranslatedString = function(handle, fallback)
        return resources[handle] or vanilla and vanilla[handle] or fallback or ""
    end
    Lang = assert(loadfile(root .. "/lua/a11y-lang.lua"))()
    return Lang, resources
end
return M
