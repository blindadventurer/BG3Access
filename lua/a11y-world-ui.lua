local M={}
function M.start()
    M.stop()
    if not Ext.Navigation then
        Ext.Utils.PrintError("[a11y] world navigation needs the BG3Access native extender build")
        return false
    end
    M.host=_G.WorldHost.new()
    if _G.CombatCore and _G.CombatHost then
        M.combatHost=_G.CombatHost.new()
        M.combat=_G.CombatCore.new(M.combatHost)
    end
    M.nav=_G.WorldCore.new(M.host,_G.WorldKeys,_G.WorldAudio,M.combat,_G.WorldField)
    if M.combatHost then M.combatHost.world=M.nav end
    M.net=Ext.Events.NetMessage:Subscribe(function(event)
        if event.Channel==_G.WorldHost.channel then
            local ok,snapshot=pcall(Ext.Json.Parse,event.Payload)
            if ok then M.host.accept(snapshot) end
        end
    end)
    M.tick=Ext.Events.Tick:Subscribe(function()
        -- Turns, the log and the aimed preview are spoken whoever owns the keys (the action
        -- bar screen included).
        if M.combat then
            -- A slow combat tick is logged as the world logs its own (a11y-world, SLOW_MS).
            local clock=Ext.Utils.MicrosecTime or function() return Ext.Utils.MonotonicTime()*1000 end
            local started=clock()
            local ok,err=pcall(M.combat.tick)
            local ms=(clock()-started)/1000
            if ms>=20 and M.host and M.host.timing then M.host.timing(string.format("combat tick %.1f ms",ms)) end
            if not ok and M.combatError~=tostring(err) then
                M.combatError=tostring(err); Ext.Utils.PrintError("[a11y] combat: "..M.combatError)
                if _G.Playtest then _G.Playtest.error("combat",M.combatError) end
            end
        end
        local ok,err=pcall(M.nav.tick)
        if not ok then
            M.nav.stop()
            if M.error~=tostring(err) then
                Ext.Utils.PrintError("[a11y] world navigation: "..tostring(err)); M.error=tostring(err)
                if _G.Playtest then _G.Playtest.error("world",M.error) end
            end
        end
    end)
    return true
end
function M.stop()
    if M.tick then Ext.Events.Tick:Unsubscribe(M.tick); M.tick=nil end
    if M.net then Ext.Events.NetMessage:Unsubscribe(M.net); M.net=nil end
    if M.nav then M.nav.stop(); M.nav=nil end
    if M.combat then pcall(M.combat.stop); M.combat=nil end
    M.host=nil; M.combatHost=nil; M.error=nil; M.combatError=nil
end
-- Owning means the keyboard. On the pad the world only reads: the game's camera and its
-- d-pad target, said as the keyboard says them.
function M.owns()
    local state=M.nav and M.nav.status()
    return state and state.active and state.keyboard or false
end
-- The game's camera pan mode on the pad (a11y-world-host): the view is off the character on purpose.
function M.panning() return M.host~=nil and M.host.pan==true end
function M.status()
    local state=M.nav and M.nav.status() or {active=false}
    state.game=M.host and M.host.status(); state.error=M.error
    state.combat=M.combat and M.combat.status(); state.combatError=M.combatError
    return state
end
return M
