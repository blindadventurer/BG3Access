local M={}
function M.start()
    M.stop()
    if not Ext.Navigation then
        Ext.Utils.PrintError("[a11y] world navigation needs the BG3Access native extender build")
        return false
    end
    M.host=_G.WorldHost.new()
    M.nav=_G.WorldCore.new(M.host,_G.WorldKeys,_G.WorldAudio)
    M.net=Ext.Events.NetMessage:Subscribe(function(event)
        if event.Channel==_G.WorldHost.channel then
            local ok,snapshot=pcall(Ext.Json.Parse,event.Payload)
            if ok then M.host.accept(snapshot) end
        end
    end)
    M.tick=Ext.Events.Tick:Subscribe(function()
        local ok,err=pcall(M.nav.tick)
        if not ok then
            M.nav.stop()
            if M.error~=tostring(err) then Ext.Utils.PrintError("[a11y] world navigation: "..tostring(err)); M.error=tostring(err) end
        end
    end)
    return true
end
function M.stop()
    if M.tick then Ext.Events.Tick:Unsubscribe(M.tick); M.tick=nil end
    if M.net then Ext.Events.NetMessage:Unsubscribe(M.net); M.net=nil end
    if M.nav then M.nav.stop(); M.nav=nil end
    M.host=nil; M.error=nil
end
function M.owns() return M.nav and M.nav.status().active or false end
function M.status()
    local state=M.nav and M.nav.status() or {active=false}
    state.game=M.host and M.host.status(); state.error=M.error
    return state
end
return M
