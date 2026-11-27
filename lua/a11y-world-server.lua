-- Read-only game visibility bridge. World actions stay in the client controller.
local M={channel="A11yWorldSight"}
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end
local function uuid(entity) return soft(function() return tostring(entity.Uuid.EntityUuid) end) end
local function owns(owner,user)
    if type(owner)~="number" or type(user)~="number" then return false end
    if owner==user then return true end
    -- Network messages identify the peer with player index zero; characters
    -- identify a particular local player slot. Only that peer owns those slots.
    local peer=user>>16
    return peer>0 and peer<0xffff and user&0xffff==0 and owner>>16==peer
end
-- Whether a body or container holds a story item, one container deep (a bag in a chest).
function M.holdsStoryItem(entity,depth)
    depth=depth or 0
    local inventories=soft(function() return entity.InventoryOwner.Inventories end)
    if not inventories then return false end
    for _,inventory in ipairs(inventories) do
        local items=soft(function() return inventory.InventoryContainer.Items end) or {}
        for _,slot in pairs(items) do
            local item=soft(function() return slot.Item end)
            local id=item and uuid(item)
            if id and soft(function() return Osi.IsStoryItem(id)==1 end) then return true end
            if item and depth<1 and M.holdsStoryItem(item,depth+1) then return true end
        end
    end
    return false
end
-- The story items of the level, for the quest helper's "guide" and "lead" levels: each with the
-- body or container that holds it (its top holder, through bags) and where that stands. Only the
-- server sees them all; the client loses a far body's inventory (Nautiloid, 2026-11-27: the
-- Otherworldly Rune on a Dead Thrall 107 m away was missing from the client and found here
-- among 1037 items). Left out: what the party carries and what a living character carries, so
-- the helper never points at someone to rob. Names go as the game's handles; the client says them.
local function nameHandle(entity)
    return soft(function() return entity.DisplayName.NameKey.Handle.Handle end)
end
function M.storyItems(actor)
    local level=soft(function() return tostring(actor.Level.LevelName) end)
    local out={}
    for _,item in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("ServerItem") end) or {}) do
        local id=uuid(item)
        if id and soft(function() return Osi.IsStoryItem(id)==1 end) then
            local holder,inner=nil,item
            for _=1,4 do
                local owner=soft(function() return inner.InventoryMember.Inventory.InventoryIsOwned.Owner end)
                if not owner then break end
                holder=owner; inner=owner
            end
            local hid=holder and uuid(holder)
            local character=hid and soft(function() return Osi.IsCharacter(hid)==1 end)
            local keep=not holder or hid~=nil
            if character then
                keep=soft(function() return Osi.IsDead(hid)==1 end)==true
                    and soft(function() return Osi.IsPartyMember(hid,1)==1 end)~=true
            end
            local at=holder or item
            local p=soft(function() local t=at.Transform.Transform.Translate; return {t[1],t[2],t[3]} end)
            local here=soft(function() return tostring(at.Level.LevelName) end)
            -- On this level only, and only what says so: global story items of later acts
            -- (the Netherstones, the Orphic Hammer) are loaded too, with no level and
            -- placeholder positions hundreds of metres off (live 2026-11-28, 18 of 25).
            if keep and p and level and here==level then
                out[#out+1]={id=id,name=nameHandle(item),holder=hid,holderName=holder and nameHandle(holder),
                    body=character==true or nil,position=p}
                if #out>=64 then break end
            end
        end
    end
    return out
end
function M.snapshot(actor,user,sequence,story)
    if not actor then return nil end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if not owns(owner,user) and not owns(partyUser,user) then return nil end
    -- SightUuid is a sight identifier, not an entity UUID. The observer's
    -- EntityViewshed contains sight GUIDs; the global aggregate maps those GUIDs
    -- to the actual visible entity handles. CanSee is empty on the live player.
    local visible=soft(function() return actor.SightEntityViewshed.Viewshed end)
    local aggregate
    if visible then
        aggregate=soft(function()
            local list=Ext.Entity.GetAllEntitiesWithComponent("ServerSightAggregatedData")
            return list[1].ServerSightAggregatedData.Entities
        end)
        if not aggregate then return nil end
    else
        visible=soft(function() return actor.ServerViewshedParticipant.CanSee end)
    end
    if not visible then return nil end
    -- states: what a sighted player sees of a door at a glance, open or shut, and whether a
    -- lock holds it. Only the server answers these (Osi.IsOpened, Osi.IsLocked).
    local out={actor=uuid(actor),sequence=sequence,entities={},states={},tiles={}}
    local actorId=out.actor
    out.entities[actorId]="allies"
    local count=0
    for _,entry in pairs(visible) do
        local data=aggregate and aggregate[entry]
        local entity=aggregate and data and data.Entity or not aggregate and entry
        local id=uuid(entity)
        if id then
            local kind
            local names=soft(function() return entity:GetAllComponentNames() end) or {}
            local isCharacter,isDoor,hasLock,hasInventory=false,false,false,false
            for _,name in ipairs(names) do
                if name=="esv::Character" or name=="ServerCharacter" then isCharacter=true
                elseif name=="eoc::item::DoorComponent" or name=="IsDoor" then isDoor=true
                elseif name=="eoc::lock::LockComponent" or name=="Lock" then hasLock=true
                elseif name=="eoc::inventory::OwnerComponent" or name=="InventoryOwner" then hasInventory=true end
            end
            local state={}
            if not isCharacter and (isDoor or hasLock) then
                if isDoor then
                    local open=soft(function() return Osi.IsOpened(id) end)
                    if type(open)=="number" then state.open=open==1 end
                end
                local locked=soft(function() return Osi.IsLocked(id) end)
                if type(locked)=="number" then state.locked=locked==1 end
            end
            local dead=isCharacter and soft(function() return Osi.IsDead(id)==1 end)
            -- Story items, the game's own flag (Osi.IsStoryItem): an item lying in sight, or one
            -- inside a body or container in sight (Shadowheart's rune in the Dead Thrall,
            -- 2026-11-27). Living characters are left out: the party carries story items too.
            if not isCharacter and soft(function() return Osi.IsStoryItem(id)==1 end) then state.story=true end
            if hasInventory and (dead or not isCharacter) and M.holdsStoryItem(entity) then state.storyInside=true end
            if next(state) then out.states[id]=state end
            if isCharacter then
                -- A corpse is neither enemy nor ally, so check death first;
                -- otherwise every body would be listed as a neutral character.
                kind=dead and "corpses"
                    or soft(function() return Osi.IsEnemy(actorId,id)==1 end) and "enemies"
                    or soft(function() return Osi.IsAlly(actorId,id)==1 end) and "allies" or "neutrals"
            end
            out.entities[id]=kind or "visible"; count=count+1
            if count>=4096 then break end
        end
    end
    -- AiGridViewshed is present on gameplay lights in BG3, not on this player.
    -- Never import a light's cells as if they were the observer's visible ground.
    local viewshed=soft(function() return actor.ServerAiGridViewshed.Viewshed end)
    out.terrainAvailable=viewshed~=nil
    if story then out.storyItems=M.storyItems(actor) end
    out.sightRange=soft(function() return actor.SightData.Sight end)
        or soft(function() return actor.Sight.Sight end)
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
        local ok,snapshot=pcall(M.snapshot,Ext.Entity.Get(request.actor),event.UserID,request.sequence,request.story==true)
        if not ok then
            M.error=tostring(snapshot)
            if M.error~=M.reportedError then Ext.Utils.PrintError("[a11y] world sight: "..M.error); M.reportedError=M.error end
        elseif snapshot then
            M.error=nil
            Ext.Net.PostMessageToUser(event.UserID,M.channel,Ext.Json.Stringify(snapshot))
        end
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
