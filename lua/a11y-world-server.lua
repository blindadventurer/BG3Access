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
-- Which of the asked quest steps the story has reached, by the game's own query
-- (Osi.QuestUpdateIsUnlocked(character, quest, step), 1 when reached). The HUD's journal copy
-- is only rebuilt when the journal opens, so it missed FoundRune (the rune taken, the journal
-- "updated", 2026-11-28) while this answered 1 at once.
function M.questSteps(actor,quests)
    local id=uuid(actor)
    local out,asked={},0
    if not id or type(quests)~="table" then return out end
    for _,q in ipairs(quests) do
        if type(q)=="table" and type(q.id)=="string" and type(q.steps)=="table" then
            -- A closed quest is the story's own record (DB_QuestIsClosed): the HUD's journal
            -- copy kept "Escape the Nautiloid" after the Nautiloid was left (2026-11-28).
            if soft(function() local rows=Osi.DB_QuestIsClosed:Get(q.id); return rows and #rows>0 end) then
                out[#out+1]=q.id.."/#closed"
            end
            for _,step in ipairs(q.steps) do
                asked=asked+1
                if asked>600 then return out end
                if type(step)=="string" and soft(function() return Osi.QuestUpdateIsUnlocked(id,q.id,step)==1 end) then
                    out[#out+1]=q.id.."/"..step
                end
            end
        end
    end
    return out
end
-- Where a lever, button or plate stands, as a sighted player sees it: "on", "off", "moving",
-- or nil for an object that keeps no position. The game keeps it in two places
-- (docs/world-navigation.md, object state):
-- - the item scripts' variable CurrentState, 0 off (the closed pose), 1 on (the open pose),
--   which the story itself reads with GetVarInteger. Spring-back levers and buttons have the
--   variable too but return to rest at once; their scripts fire one Event where the
--   two-position ones fire a pair, so an object with an Event keeps no position;
-- - the constellation blackboard's Cnst.AnimationState.CurrentState, 0 and 2 the two sides
--   (2 the "On" output of Lever.clc), 4 and 5 on the way. Whether GetVarInteger reaches the
--   blackboard is not known yet; the reading goes to the log either way.
-- An object found to have neither is not asked again.
M.noSwitch={}
M.sentReading={}
local CNST="Cnst.AnimationState.CurrentState"
function M.switchOf(id)
    if M.noSwitch[id] then return nil end
    local script=soft(function() return Osi.GetVarInteger(id,"CurrentState") end)
    local springs=script~=nil and soft(function() return Osi.GetVarString(id,"Event") end)
    local cnst=script==nil and soft(function() return Osi.GetVarInteger(id,CNST) end) or nil
    local reading={script=script,springs=springs,cnst=cnst}
    if type(script)=="number" and springs==nil then return script==0 and "off" or "on",reading end
    if type(cnst)=="number" then return cnst==0 and "off" or cnst==2 and "on" or "moving",reading end
    if script==nil and cnst==nil then M.noSwitch[id]=true end
    return nil,reading
end
function M.snapshot(actor,user,sequence,story,quests,regions)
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
            local isCharacter,isDoor,hasLock,hasInventory,usable=false,false,false,false,false
            for _,name in ipairs(names) do
                if name:find("UseAction",1,true) then usable=true end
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
            if not isCharacter and usable then
                local switch,reading=M.switchOf(id)
                if switch then state.switch=switch end
                -- The server's item flags: TransformChanged decides whether facing is said (the
                -- story turned or moved the object); the rest goes to the log until a test
                -- shows what Activated means (docs/world-navigation.md, object state).
                local flags=soft(function() return tostring(entity.ServerItem.Flags) end)
                if flags and flags:find("TransformChanged",1,true) then state.moved=true end
                -- Sent when it differs from what was sent for this object last, so the log
                -- holds every change and the snapshot does not carry it each time.
                local key=tostring(flags).."|"..(reading and (tostring(reading.script).."|"..tostring(reading.springs)
                    .."|"..tostring(reading.cnst)) or "")
                local any=flags~=nil or (reading and (reading.script~=nil or reading.cnst~=nil))
                if any and M.sentReading[id]~=key then
                    M.sentReading[id]=key
                    state.reading={flags=flags,switch=reading}
                end
            end
            local dead=isCharacter and soft(function() return Osi.IsDead(id)==1 end)
            -- Story items, the game's own flag (Osi.IsStoryItem): an item lying in sight, or one
            -- inside a body or container in sight (Shadowheart's rune in the Dead Thrall,
            -- 2026-11-27). Living characters are left out: the party carries story items too.
            if not isCharacter and soft(function() return Osi.IsStoryItem(id)==1 end) then state.story=true end
            if hasInventory and (dead or not isCharacter) and M.holdsStoryItem(entity) then state.storyInside=true end
            if next(state) then out.states[id]=state end
            local hidden=false
            if isCharacter then
                -- A corpse is neither enemy nor ally, so check death first;
                -- otherwise every body would be listed as a neutral character.
                kind=dead and "corpses"
                    or soft(function() return Osi.IsEnemy(actorId,id)==1 end) and "enemies"
                    or soft(function() return Osi.IsAlly(actorId,id)==1 end) and "allies" or "neutrals"
                -- Someone not on our side who sneaks or is invisible is not seen by a sighted
                -- player either: the game's own story checks use the SNEAKING status and
                -- IsInvisible (Act1_DEN_Apprentice, Act1_HAG_HagLair_Combat goals). Listing
                -- them would give an ambush away (no-spoilers rule, 2026-11-30).
                if kind=="enemies" or kind=="neutrals" then
                    hidden=soft(function() return Osi.HasActiveStatus(id,"SNEAKING")==1 end)==true
                        or soft(function() return Osi.IsInvisible(id)==1 end)==true
                end
            end
            if hidden then out.states[id]=nil
            else out.entities[id]=kind or "visible"; count=count+1 end
            if count>=4096 then break end
        end
    end
    -- AiGridViewshed is present on gameplay lights in BG3, not on this player.
    -- Never import a light's cells as if they were the observer's visible ground.
    local viewshed=soft(function() return actor.ServerAiGridViewshed.Viewshed end)
    out.terrainAvailable=viewshed~=nil
    if story then out.storyItems=M.storyItems(actor) end
    if quests then out.questSteps=M.questSteps(actor,quests) end
    if regions then out.regions=M.regions(regions) end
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
-- A move in a fight, walked by the story's own command (Osi.CharacterMoveToPosition), which
-- in turn-based mode follows the game's path and spends movement as the game does (live
-- 2026-11-28, Avernus: Lae'zel 1.5 m, movement 9 -> 7.5). The controller order and the
-- injected click were both refused in that fight. The command does not path to a point it
-- cannot reach, it places the character there (the old nav layer drowned the player that
-- way), so the client sends only the end of a route the game found, and the server checks
-- the character is the sender's, that it is its turn, and that the point is within the
-- movement left.
local movementId
local function movementLeft(entity)
    if not movementId then
        for _,id in ipairs(soft(function() return Ext.StaticData.GetAll("ActionResource") end) or {}) do
            local resource=soft(function() return Ext.StaticData.Get(id,"ActionResource") end)
            if resource and resource.Name=="Movement" then movementId=tostring(id); break end
        end
    end
    return soft(function()
        for id,entries in pairs(entity.ActionResources.Resources) do
            if tostring(id)==movementId then return entries[1].Amount end
        end
    end)
end
function M.combatMove(actor,user,point)
    if not actor or type(point)~="table" then return false,"no actor" end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if not owns(owner,user) and not owns(partyUser,user) then return false,"not the sender's character" end
    local x,y,z=tonumber(point[1]),tonumber(point[2]),tonumber(point[3])
    if not x or not y or not z or x~=x or y~=y or z~=z then return false,"invalid point" end
    if soft(function() return actor.TurnBased.IsActiveCombatTurn end)~=true then return false,"not its turn" end
    local id=uuid(actor)
    local px,py,pz=Osi.GetPosition(id)
    local left=movementLeft(actor)
    if not px or not left then return false,"position or movement unknown" end
    local straight=math.sqrt((x-px)^2+(y-py)^2+(z-pz)^2)
    if straight>left+0.5 then return false,string.format("%.1f m away, %.1f m left",straight,left) end
    local ok,err=pcall(function() Osi.CharacterMoveToPosition(id,x,y,z,"Run","A11yCombatMove") end)
    return ok,ok and nil or tostring(err)
end
-- An action on a creature in a fight, by the story's own command (Osi.UseSpell). The game
-- walks the caster into range within its movement and spends what the action costs; out of
-- reach it walks as far as it can and keeps the action (live 2026-11-28). Only the sender's
-- character, on its turn, with a spell in its own spell book, on a living combatant.
local function knows(actor,spell)
    local list=soft(function() return actor.SpellBook.Spells end)
    for _,entry in ipairs(list or {}) do
        if soft(function() return entry.Id.Prototype end)==spell then return true end
    end
    return false
end
function M.combatUse(actor,user,use)
    if not actor or type(use)~="table" or type(use.spell)~="string" or type(use.target)~="string" then return false,"bad request" end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if not owns(owner,user) and not owns(partyUser,user) then return false,"not the sender's character" end
    local target=Ext.Entity.Get(use.target)
    if not target then return false,"no target" end
    -- What a sighted player may click with an action readied: a living creature, in a fight or
    -- out of one (attacking out of a fight starts one, as in the game; the player's call,
    -- 2026-11-30: no protective limit, it breaks immersion), or a breakable object (an item with
    -- health: the weak bottom of a cage). The game's own command checks range, sight and costs.
    local breakable=soft(function() return target.ServerItem end)~=nil and (soft(function() return target.Health.Hp end) or 0)>0
    local creature=soft(function() return target.ServerCharacter end)~=nil
    if not breakable and not creature then return false,"not a creature or a breakable object" end
    if creature and soft(function() return Osi.IsDead(use.target)==1 end) then return false,"no living target" end
    local fighting=soft(function() return actor.CombatParticipant.CombatHandle end)~=nil
        or soft(function() return actor.TurnBased.IsActiveCombatTurn end)==true
    if fighting and soft(function() return actor.TurnBased.IsActiveCombatTurn end)~=true then return false,"not its turn" end
    if not knows(actor,use.spell) then return false,"spell not in its spell book" end
    local ok,err=pcall(function() Osi.UseSpell(uuid(actor),use.spell,use.target) end)
    return ok,ok and nil or tostring(err)
end
-- Which level each asked object stands on, by the game's own query (Osi.GetRegion, as the
-- story uses it: GetRegion(S_Player_Laezel, "CRE_Main_A") in the Act 1 goals). The quest
-- helper asks for the objects of an open objective that the client does not hold, to lead to
-- the level they are on (2026-11-30).
function M.regions(ids)
    local out,asked={},0
    if type(ids)~="table" then return out end
    for _,id in ipairs(ids) do
        asked=asked+1
        if asked>64 then break end
        if type(id)=="string" then
            local level=soft(function() return Osi.GetRegion(id) end)
            if type(level)=="string" and level~="" then out[id]=level end
        end
    end
    return out
end
-- A walk out of a fight when the controller order is refused (live 2026-11-30, the beach after
-- the crash: "no executable action for target" for every point, even 10 m away), by the same
-- story command as a fight's move. That command places rather than walks a point it cannot
-- reach, so it gets only short legs the game routes to: the client sends a point of the
-- game's own route, and the server routes to it again from where the character stands now and
-- refuses unless the route is complete, ends at the point and is at most 45 m of walking.
-- While the leg lasts, a jump of more than 4 m in one tick is reported, never repeated.
local LEG_MAX=45
local function dist(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
function M.walkMove(actor,user,point)
    if not actor or type(point)~="table" then return false,"no actor" end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if not owns(owner,user) and not owns(partyUser,user) then return false,"not the sender's character" end
    if soft(function() return actor.CombatParticipant.CombatHandle end) then return false,"in a fight" end
    local x,y,z=tonumber(point[1]),tonumber(point[2]),tonumber(point[3])
    if not x or not y or not z or x~=x or y~=y or z~=z then return false,"invalid point" end
    local id=uuid(actor)
    local px,py,pz=Osi.GetPosition(id)
    if not px then return false,"position unknown" end
    local path=Ext.Level.BeginPathfindingImmediate(actor,{x,y,z})
    if not path then return false,"path allocation failed" end
    local okPath,why=pcall(function()
        path.CanUseLadders=true; path.CloseEnoughMin=0; path.CloseEnoughMax=0.5
        local found=Ext.Level.FindPath(path)
        if found~=true or path.DestinationReached~=true or #path.Nodes==0 then return "no complete route" end
        local last,walked={px,py,pz},0
        for _,node in ipairs(path.Nodes) do local p=node.Position; walked=walked+dist(last,{p[1],p[2],p[3]}); last={p[1],p[2],p[3]} end
        if dist(last,{x,y,z})>1 then return "route ends away from the point" end
        if walked>LEG_MAX then return string.format("leg %.0f m, more than %d",walked,LEG_MAX) end
    end)
    Ext.Level.ReleasePath(path)
    if not okPath then return false,tostring(why) end
    if why then return false,why end
    local ok,err=pcall(function() Osi.CharacterMoveToPosition(id,x,y,z,"Run","A11yGuideMove") end)
    if ok then M.watchLeg(id,{px,py,pz},actor) end
    return ok,ok and nil or tostring(err)
end
-- Shift+Delete: stop a server leg the way the game's own scripts stop a scripted walk
-- (PurgeOsirisQueue after CharacterMoveToPosition, 30 goal files).
function M.walkStop(actor,user)
    if not actor then return false,"no actor" end
    local owner=soft(function() return actor.ServerCharacter.UserID end)
    local partyUser=soft(function() return actor.PartyMember.UserId end)
    if not owns(owner,user) and not owns(partyUser,user) then return false,"not the sender's character" end
    if M.legTick then Ext.Events.Tick:Unsubscribe(M.legTick); M.legTick=nil end
    local ok,err=pcall(function() Osi.PurgeOsirisQueue(uuid(actor)) end)
    return ok,ok and nil or tostring(err)
end
-- A fight stops the leg at once (live 2026-11-30: a fight began during a leg and the character
-- had 0 of 9 m of movement on its first turn): the story command would walk on in turn-based
-- mode and spend the movement.
function M.watchLeg(id,from,actor)
    if M.legTick then Ext.Events.Tick:Unsubscribe(M.legTick); M.legTick=nil end
    local last,ticks=from,0
    M.legTick=Ext.Events.Tick:Subscribe(function()
        ticks=ticks+1
        if actor and soft(function() return actor.CombatParticipant.CombatHandle end) then
            pcall(function() Osi.PurgeOsirisQueue(id) end)
            M.legCombat=true
            if M.legTick then Ext.Events.Tick:Unsubscribe(M.legTick); M.legTick=nil end
            return
        end
        local x,y,z=Osi.GetPosition(id)
        if x then
            local here={x,y,z}
            if dist(here,last)>4 then
                M.jump={from=last,to=here}
                Ext.Utils.PrintError(string.format("[a11y] guide leg: the character jumped %.1f m in one tick",dist(here,last)))
            end
            last=here
        end
        if ticks>3600 and M.legTick then Ext.Events.Tick:Unsubscribe(M.legTick); M.legTick=nil end
    end)
end
function M.listen()
    if _G.A11Y_WORLD_SERVER then Ext.Events.NetMessage:Unsubscribe(_G.A11Y_WORLD_SERVER) end
    _G.A11Y_WORLD_SERVER=Ext.Events.NetMessage:Subscribe(function(event)
        if event.Channel~=M.channel then return end
        local request=soft(function() return Ext.Json.Parse(event.Payload) end)
        if type(request)=="table" and type(request.actor)=="string"
            and (type(request.move)=="table" or type(request.use)=="table" or type(request.walk)=="table" or request.stop==true) then
            local actor=Ext.Entity.Get(request.actor)
            local ok,why
            if request.use then ok,why=M.combatUse(actor,event.UserID,request.use)
            elseif request.walk then ok,why=M.walkMove(actor,event.UserID,request.walk)
            elseif request.stop then ok,why=M.walkStop(actor,event.UserID)
            else ok,why=M.combatMove(actor,event.UserID,request.move) end
            M.lastMove={ok=ok,why=why,point=request.move or request.walk,walk=request.walk and true or nil}
            if not ok then Ext.Utils.PrintWarning("[a11y] combat move refused: "..tostring(why)) end
            soft(function() Ext.Net.PostMessageToUser(event.UserID,M.channel,Ext.Json.Stringify({moveResult=true,ok=ok,why=why})) end)
            return
        end
        if type(request)~="table" or type(request.actor)~="string" or type(request.sequence)~="number" then return end
        local ok,snapshot=pcall(M.snapshot,Ext.Entity.Get(request.actor),event.UserID,request.sequence,request.story==true,
            type(request.quests)=="table" and request.quests or nil,type(request.regions)=="table" and request.regions or nil)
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
