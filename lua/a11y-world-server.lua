-- Read-only game visibility bridge. World actions stay in the client controller.
local M={channel="A11yWorldSight"}
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end
local function uuid(entity) return soft(function() return tostring(entity.Uuid.EntityUuid) end) end
function M.snapshot(actor,user,sequence)
    if not actor then return nil end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if owner~=user and partyUser~=user then return nil end
    -- SightUuid may identify a separate sight entity. Use its actual component
    -- when the controlled character doesn't carry the viewshed itself.
    local sight=soft(function() return Ext.Entity.Get(actor.SightData.SightUuid) end)
    local visible=soft(function() return actor.ServerViewshedParticipant.CanSee end)
        or soft(function() return sight.ServerViewshedParticipant.CanSee end)
    if not visible then return nil end
    local out={actor=uuid(actor),sequence=sequence,entities={},tiles={}}
    local actorId=out.actor
    out.entities[actorId]="allies"
    local count=0
    for _,entity in pairs(visible) do
        local id=uuid(entity)
        if id then
            local kind
            local names=soft(function() return entity:GetAllComponentNames() end) or {}
            local isCharacter=false
            for _,name in ipairs(names) do if name=="esv::Character" or name=="ServerCharacter" then isCharacter=true; break end end
            if isCharacter then
                kind=soft(function() return Osi.IsEnemy(actorId,id)==1 end) and "enemies"
                    or soft(function() return Osi.IsAlly(actorId,id)==1 end) and "allies" or "neutrals"
            end
            out.entities[id]=kind or "visible"; count=count+1
            if count>=4096 then break end
        end
    end
    local viewshed=soft(function() return actor.ServerAiGridViewshed.Viewshed end)
        or soft(function() return sight.ServerAiGridViewshed.Viewshed end)
    if viewshed then
        count=0
        for subgrid,rows in pairs(viewshed) do
            for _,cells in pairs(rows) do
                for _,cell in pairs(cells) do
                    out.tiles[#out.tiles+1]=tostring(subgrid)..":"..cell.X..":"..cell.Y
                    count=count+1
                    if count>=16000 then break end
                end
                if count>=16000 then break end
            end
            if count>=16000 then break end
        end
    end
    return out
end
function M.listen()
    if _G.A11Y_WORLD_SERVER then Ext.Events.NetMessage:Unsubscribe(_G.A11Y_WORLD_SERVER) end
    _G.A11Y_WORLD_SERVER=Ext.Events.NetMessage:Subscribe(function(event)
        if event.Channel~=M.channel then return end
        local request=soft(function() return Ext.Json.Parse(event.Payload) end)
        if type(request)~="table" or type(request.actor)~="string" or type(request.sequence)~="number" then return end
        local snapshot=soft(function() return M.snapshot(Ext.Entity.Get(request.actor),event.UserID,request.sequence) end)
        if snapshot then Ext.Net.PostMessageToUser(event.UserID,M.channel,Ext.Json.Stringify(snapshot)) end
    end)
    M.netId=_G.A11Y_WORLD_SERVER
    return true
end
function M.stop()
    if M.netId then
        Ext.Events.NetMessage:Unsubscribe(M.netId)
        if _G.A11Y_WORLD_SERVER==M.netId then _G.A11Y_WORLD_SERVER=nil end
        M.netId=nil
    end
end
return M
