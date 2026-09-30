-- BG3 adapter for the portable world-navigation module. Every entity read below
-- is filtered by the controlled character's game-owned sight snapshot first.
local M={channel="A11yWorldSight"}
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end
local function copy(p) return p and {p[1],p[2],p[3]} end
local function distance(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
local function uuid(e) return soft(function() return tostring(e.Uuid.EntityUuid) end) end
local function component(e,name) return soft(function() return e[name] end) end
local hazardous={Fire=true,Hellfire=true,HolyFire=true,TrialFire=true,Lava=true,Acid=true,CausticBrine=true,
    Poison=true,WyvernPoison=true,PurpleWormPoison=true,SerpentVenom=true,WaterElectrified=true,BloodElectrified=true,
    WaterFrozen=true,BloodFrozen=true,Grease=true,Web=true,ShadowCursedVines=true,SpikeGrowth=true,
    BlackTentacles=true,BladeBarrier=true,WaterCloudElectrified=true,PoisonCloud=true,ExplosionCloud=true,
    CloudkillCloud=true,StinkingCloud=true,DarknessCloud=true,DrowPoisonCloud=true}
local function translated(value)
    if not value then return nil end
    local text=soft(function() return value:Get() end)
    if type(text)=="string" and text~="" then return _G.A11y.unmarkup(text) end
    return soft(function()
        local handle=soft(function() return value.Handle.Handle end) or value.Handle or value
        local text=Ext.Loca.GetTranslatedString(handle)
        return type(text)=="string" and text~="" and _G.A11y.unmarkup(text) or nil
    end)
end
function M.new()
    local api=Ext.Navigation
    local h={visible={},known={},sightAt=-math.huge,requestedAt=-math.huge,sequence=0,
        lastSequence=0,clips={},warnings={},actor=nil,scene=nil,pending={},knownCount=0,loopState={},surfaces={},markers={}}
    function h.time() return Ext.Utils.MonotonicTime()/1000 end
    function h.translate(key, fallback)
        return _G.Lang and _G.Lang.t(key, fallback) or fallback or key
    end
    function h.format(key, fallback, ...)
        return _G.Lang and _G.Lang.f(key, fallback, ...) or string.format(fallback, ...)
    end
    function h.speak(text,interrupt) _G.Nav.say(text,interrupt) end
    function h.loadConfig() return soft(function() return Ext.Json.Parse(Ext.IO.LoadFile("A11y/world-navigation.json")) end) end
    function h.saveConfig(config) Ext.IO.SaveFile("A11y/world-navigation.json",Ext.Json.Stringify(config)) end
    function h.publish(context,chords) return api.SetInputContext(context,chords) end
    function h.release() api.ResetInput() end
    function h.poll() return api.PollInput() end
    function h.held() return api.GetHeldInput() end
    function h.audioActive(active) api.SetAudioActive(active) end
    function h.stopAudio() h.loopState={}; api.StopAudio() end
    function h.tone(slot,hz,gain,pan) return api.SetTone(slot,hz,gain,pan) end
    local function sound(name)
        if h.clips[name]~=nil then return h.clips[name] or nil end
        local relative=name:find("/",1,true) and name or
            ((name:find("^review_") or name=="compass_north" or name:find("^control_") or name:find("^fog_") or name:find("^object_") or name=="up" or name=="down") and name or "interactables/"..name)
        local paths={"Mods/BG3Access/ScriptExtender/Audio/world/","Mods/GustavX/ScriptExtender/Audio/world/"}
        local bytes=soft(function() return Ext.IO.LoadFile("A11y/audio/world/"..relative..".wav") end)
        for _,path in ipairs(paths) do
            if type(bytes)=="string" and #bytes>0 then break end
            bytes=soft(function() return Ext.IO.LoadFile(path..relative..".wav","data") end)
        end
        h.clips[name]=type(bytes)=="string" and #bytes>0 and bytes or false
        if not h.clips[name] then Ext.Utils.PrintWarning("[a11y] missing navigation sound: "..relative) end
        return h.clips[name] or nil
    end
    function h.cue(name,gain,pan,pitch) local bytes=sound(name); return bytes and api.PlayCue(bytes,gain,pan,pitch) or false end
    function h.loop(slot,name,gain,pan,pitch)
        pitch=pitch or 1
        local last=h.loopState[slot]; local now=h.time()
        if last and last.name==name and math.abs(last.gain-gain)<0.01 and math.abs(last.pan-pan)<0.01
            and math.abs(last.pitch-pitch)<0.01 and now-last.at<2 then return true end
        local bytes=sound(name); local ok=bytes and api.SetLoopCue(slot,bytes,gain,pan,pitch) or false
        if ok then h.loopState[slot]={name=name,gain=gain,pan=pan,pitch=pitch,at=now} end
        return ok
    end
    function h.accept(snapshot)
        if type(snapshot)~="table" or not h.actor or snapshot.actor~=h.actor.id
            or type(snapshot.sequence)~="number" or snapshot.sequence<h.lastSequence or snapshot.sequence>h.sequence then return false end
        if type(snapshot.entities)~="table" or type(snapshot.tiles)~="table" then return false end
        local request=h.pending[snapshot.sequence]
        if not request or request.scene~=h.scene or h.time()-request.at>1.2 then return false end
        h.visible=snapshot.entities; h.lastSequence=snapshot.sequence; h.sightAt=h.time()
        for _,key in ipairs(snapshot.tiles) do
            if type(key)=="string" and not h.known[key] then h.known[key]=true; h.knownCount=h.knownCount+1 end
        end
        for seq in pairs(h.pending) do if seq<=snapshot.sequence then h.pending[seq]=nil end end
        return true
    end
    local movementId
    local function movement(entity)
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
    function h.context()
        local function blocked(reason) h.reason=reason; return nil end
        if not api.CanOwnInput() then return blocked("game unfocused or controller input") end
        if _G.GraphUI and _G.GraphUI.owns() then return blocked("graph screen owns input") end
        if _G.Pad.editing then return blocked("text editing") end
        local widgets=_G.Pad.findWidgets()
        -- The WorldContextMenu widget is always present on the HUD. Only its
        -- attached popup's IsOpen property means that the player opened a menu.
        if _G.Pad.contextPopup(widgets) then return blocked("context menu open") end
        for _,widget in ipairs(widgets) do
            if widget.visible~=false and (widget.name=="Dialogue" or widget.name=="Dialogue_c") then return blocked("dialogue screen") end
        end
        if _G.Pad.readerScope(widgets)~="world" then return blocked("screen is not world HUD") end
        local entity=_G.Nav.me(); local p=entity and _G.Nav.positionOf(entity); local id=entity and uuid(entity)
        if not p or not id then return blocked("no controlled character") end
        local flags=soft(function() return tostring(entity.ClientCharacter.Flags) end) or ""
        if flags:find("InDialog",1,true) then return blocked("character in dialogue") end
        local level=soft(function() return tostring(entity.Level.LevelName) end) or _G.Nav.levelName()
        if not level then return blocked("no character level") end
        h.reason=nil
        local scene=level.."/"..id
        if h.scene~=scene then
            h.scene=scene; h.visible={}; h.known={}; h.knownCount=0; h.sightAt=-math.huge
            h.requestedAt=-math.huge; h.lastSequence=0; h.pending={}
        end
        local combat=component(entity,"CombatParticipant")
        h.actor={entity=entity,id=id,position=p,name=_G.Nav.nameOf(entity) or h.translate("h96f6b1b9g8bb5g41ccgaac1g8d71aebf1095", "Character"),
            context=scene,combat=combat and soft(function() return combat.CombatHandle end)~=nil,movement=movement(entity)}
        local now=h.time()
        if now-h.requestedAt>=0.4 then
            h.sequence=h.sequence+1; h.requestedAt=now
            h.pending[h.sequence]={scene=scene,at=now}
            for seq,request in pairs(h.pending) do if now-request.at>1.2 then h.pending[seq]=nil end end
            Ext.Net.PostMessageToServer(M.channel,Ext.Json.Stringify({actor=id,sequence=h.sequence}))
        end
        if now-h.sightAt>1.2 then h.visible={} end
        return h.actor
    end
    function h.surface(point)
        local p,key=api.SampleSurface(point)
        if not p or not h.known[key] then return nil end
        return copy(p)
    end
    function h.heights(x,z) return Ext.Level.GetHeightsAt(x,z) end
    function h.trace(from,to)
        local d=distance(from,to); if d<0.001 then return copy(from) end
        local steps=math.min(100,math.max(1,math.ceil(d/0.2))); local last=copy(from)
        for i=1,steps do
            local fraction=i/steps
            local p=h.surface({from[1]+(to[1]-from[1])*fraction,last[2],from[3]+(to[3]-from[3])*fraction})
            if not p or math.abs(p[2]-last[2])>0.45 then return last end
            last=p
        end
        return last
    end
    function h.path(from,to,entity)
        local path=Ext.Level.BeginPathfindingImmediate(entity,to)
        if not path then return nil end
        local ok,result=pcall(function()
            local found=Ext.Level.FindPath(path)
            local nodes={}; for _,node in ipairs(path.Nodes) do nodes[#nodes+1]=copy(node.Position) end
            local endpoint=nodes[#nodes]
            local reached=found==true and path.DestinationReached==true and endpoint and distance(endpoint,to)<0.6
            local cost=0; local last=from
            for _,p in ipairs(nodes) do cost=cost+distance(last,p); last=p end
            -- Keep geometric distance separate from authoritative movement cost;
            -- the game controller owns difficult-terrain, jump and action costs.
            return {reached=reached==true,cost=cost,nodes=nodes,straight=#nodes<=2 and reached==true}
        end)
        Ext.Level.ReleasePath(path)
        return ok and result or nil
    end
    local function record(entity,id,kind)
        local position=_G.Nav.positionOf(entity)
        if not position then return nil end
        local components=_G.Nav.compSet(entity) or {}
        if components["eoc::inventory::MemberComponent"] and component(entity,"InventoryMember")
            and soft(function() return entity.InventoryMember.Inventory end)~=nil then return nil end
        if kind=="visible" then
            if components.IsDoor then kind="doors"
            elseif components["eoc::item::PortalComponent"] or components.ItemPortal or components.LevelTransition then kind="exits"
            elseif components.Trap then kind="traps"
            elseif components["eoc::inventory::OwnerComponent"] or components.InventoryOwner then kind="containers"
            elseif components.CanInteract or components.UseAction then kind="objects"
            elseif components["ecl::Item"] or components.ClientItem then kind="items"
            elseif components["ecl::Character"] or components.ClientCharacter then kind="neutrals"
            else return nil end
        end
        local name=_G.Nav.nameOf(entity) or h.translate("World" .. kind, kind)
        local health=component(entity,"Health")
        return {id=id,entity=entity,position=position,name=name,kind=kind,visible=true,
            poi=components["eoc::item::MapMarkerStyleComponent"]==true or components.MapMarkerStyle==true,
            health=health and soft(function() return h.format("PositionOf", "%s of %s", health.Hp, health.MaxHp) end)}
    end
    function h.resolve(id,actor)
        local marker=h.markers[id]
        if marker and actor and actor.context==h.scene and h.time()-h.sightAt<=1.2 and h.surface(marker.position) then return marker end
        local surface=h.surfaces[id]
        if surface and actor and actor.context==h.scene and h.time()-h.sightAt<=1.2 then
            local p,key,ground,cloud=api.SampleSurface(surface.position)
            if p and h.known[key] and (tostring(ground)==surface.surfaceType or tostring(cloud)==surface.surfaceType)
                and math.abs(p[2]-surface.position[2])<0.4 then return surface end
            return nil
        end
        local kind=h.visible[id]
        if not kind or h.time()-h.sightAt>1.2 or not actor or actor.context~=h.scene then return nil end
        local entity=Ext.Entity.Get(id); return entity and record(entity,id,kind) or nil
    end
    function h.scan(center,range,actor)
        if h.time()-h.sightAt>1.2 then return nil end
        local out={}; local surfaces={}; h.surfaces={}; h.markers={}
        for id in pairs(h.visible) do
            local item=h.resolve(id,actor)
            if item and distance(center,item.position)<=range then out[#out+1]=item end
        end
        -- Report the edge of already seen ground without probing unseen geometry.
        -- The marker is the last known walkable point, not a hidden destination.
        for i=0,7 do
            local r=i*math.pi/4; local last=copy(center); local reached=false
            for d=0.5,math.min(range,20),0.5 do
                local p,key,ground,cloud=api.SampleSurface({center[1]+math.sin(r)*d,last[2],center[3]+math.cos(r)*d})
                if not p or math.abs(p[2]-last[2])>0.45 then break end
                if not h.known[key] then reached=distance(center,last)>1; break end
                last=copy(p)
                for _,surfaceType in ipairs({tostring(ground),tostring(cloud)}) do
                    if hazardous[surfaceType] and (not surfaces[surfaceType] or distance(center,p)<surfaces[surfaceType].distance) then
                        if not h.surfaceNames then
                            h.surfaceNames={}
                            for _,template in ipairs(api.GetSurfaceTemplates()) do
                                h.surfaceNames[tostring(template.SurfaceType)]={name=translated(template.DisplayName),description=translated(template.Description)}
                            end
                        end
                        local text=h.surfaceNames[surfaceType] or {}
                        local entry={id="surface/"..surfaceType,name=text.name or h.translate("HazardousSurface", "Hazardous surface"),
                            description=text.description,kind="hazards",position=copy(p),visible=true,surfaceType=surfaceType,distance=distance(center,p)}
                        surfaces[surfaceType]=entry
                    end
                end
            end
            if reached then
                local marker={id="frontier/"..i,position=last,name=h.translate("UnexploredBoundary", "Unexplored boundary"),kind="unexplored",visible=true}
                out[#out+1]=marker; h.markers[marker.id]=marker
            end
        end
        for _,entry in pairs(surfaces) do out[#out+1]=entry; h.surfaces[entry.id]=entry end
        return out
    end
    function h.act(actor,point,target,moveOnly)
        if actor.context~=h.scene then return false,h.translate("TargetNoLongerAvailable", "Target no longer available") end
        local ok=api.ActAt(actor.entity,point,target,moveOnly)
        return ok,moveOnly and h.translate("MovementUnavailable", "Movement unavailable")
            or h.translate("InteractionUnavailable", "Interaction unavailable")
    end
    function h.inspect(item)
        local fresh=h.resolve(item.id,h.actor)
        return fresh and fresh.entity and api.ActAt(h.actor.entity,fresh.position,fresh.entity,false,true) or false
    end
    function h.place(point)
        if not h.surface(point) then return h.translate("LocationUnknown", "Location unknown") end
        local name=soft(function() return _G.Nav.placeOf({pos=point}) end)
        return name or _G.Nav.levelName() or h.translate("LocationUnknown", "Location unknown")
    end
    function h.description(item)
        local fresh=h.resolve(item.id,h.actor); if not fresh then return h.translate("TargetNoLongerAvailable", "Target no longer available") end
        if fresh.kind=="hazards" then return fresh.description or fresh.name end
        local text=translated(soft(function() return fresh.entity.ClientItem.Template.Description end))
            or translated(soft(function() return fresh.entity.DisplayName.Title end))
        return text or fresh.name
    end
    function h.status()
        local count=0; for _ in pairs(h.visible) do count=count+1 end
        local running,err=api.GetAudioStatus()
        return {sightReady=h.time()-h.sightAt<=1.2,visibleEntities=count,knownTiles=h.knownCount,scene=h.scene,reason=h.reason,
            audio={running=running,error=err}}
    end
    return h
end
return M
