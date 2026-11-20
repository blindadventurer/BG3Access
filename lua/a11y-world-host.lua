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
    function h.diagnostic(kind,data)
        -- Keep user commands and their query results after the console closes.
        -- No per-tile writes: the cursor records a changed outcome or a heartbeat.
        local row={kind=kind,at=h.time(),data=data}
        h.diagnostics=h.diagnostics or {}
        h.diagnostics[#h.diagnostics+1]=row
        while #h.diagnostics>100 do table.remove(h.diagnostics,1) end
        soft(function()
            local json=Ext.Json.Stringify(row)
            if Ext.Utils.Print then Ext.Utils.Print("[world-nav] "..json) end
            Ext.IO.SaveFile("A11y/world-diagnostics.json",Ext.Json.Stringify({rows=h.diagnostics}))
        end)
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
        h.states=type(snapshot.states)=="table" and snapshot.states or {}
        h.terrainAvailable=snapshot.terrainAvailable~=false
        h.sightRange=type(snapshot.sightRange)=="number" and snapshot.sightRange==snapshot.sightRange
            and math.max(0,math.min(100,snapshot.sightRange)) or nil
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
        local function blocked(reason)
            if h.reason~=reason then h.diagnostic("context",{reason=reason}) end
            h.reason=reason; return nil
        end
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
        if h.reason then h.diagnostic("context",{reason="world HUD active"}) end
        h.reason=nil
        local scene=level.."/"..id
        if h.scene~=scene then
            h.scene=scene; h.visible={}; h.states={}; h.known={}; h.knownCount=0; h.sightAt=-math.huge
            h.requestedAt=-math.huge; h.lastSequence=0; h.pending={}; h.terrainAvailable=nil; h.sightRange=nil
        end
        local combat=component(entity,"CombatParticipant")
        h.actor={entity=entity,id=id,position=p,name=_G.Nav.nameOf(entity) or h.translate("h96f6b1b9g8bb5g41ccgaac1g8d71aebf1095", "Character"),
            context=scene,combat=combat and soft(function() return combat.CombatHandle end)~=nil,movement=movement(entity),
            stepHeight=soft(function() return entity.ClientCharacter.Template.MovementStepUpHeight.Value end) or 0.45}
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
        local p,key,flags=api.SampleSurface(point)
        local function rejected(reason,hit)
            h.lastSurface={accepted=false,reason=reason,point=copy(point),sample=copy(p),flags=not p and flags or nil,
                hit=hit and copy(hit.Position),physicsGroup=hit and tostring(hit.PhysicsGroup)}
            return nil
        end
        if not p or not key then return rejected(key or "no walkable navigation tile") end
        if not h.known[key] then
            -- The live observer has entity sight but no AiGridViewshed (those
            -- grids belong to lights). Admit new ground only with a fresh sight
            -- reply, within the observer's range, and an unobstructed game
            -- physics ray. Respect game sight-through flags while retaining
            -- floor/ceiling hits when the requested surface is on another level.
            if h.terrainAvailable~=false then return rejected("tile is outside observer ground viewshed") end
            if not h.actor or not h.sightRange then return rejected("observer range unavailable") end
            if h.time()-h.sightAt>1.2 then return rejected("observer sight expired") end
            if distance(h.actor.position,p)>h.sightRange then return rejected("outside observer sight range") end
            local origin=h.actor.position
            local ok,hits=pcall(Ext.Level.RaycastAll,
                {origin[1],origin[2]+1.0,origin[3]},{p[1],p[2]+1.0,p[3]},5,0xC10,0,0)
            if not ok then return rejected("visibility physics query failed") end
            for i,position in ipairs(hits.Positions) do
                local group=tostring(hits.PhysicsGroup[i]); local normal=hits.Normals[i]
                local transparent=group:find("CanSeeThrough",1,true)~=nil
                local floor=normal and math.abs(normal[2])>0.7 and math.abs(p[2]-origin[2])>0.8
                if not transparent or floor then
                    return rejected("visibility ray is occluded",{Position=position,PhysicsGroup=group})
                end
            end
            h.known[key]=true; h.knownCount=h.knownCount+1
        end
        h.lastSurface={accepted=true,point=copy(point),sample=copy(p),key=key}
        return copy(p)
    end
    function h.heights(x,z) return Ext.Level.GetHeightsAt(x,z) end
    function h.trace(from,to)
        h.lastTrace={from=copy(from),to=copy(to),reason="complete"}
        local d=distance(from,to); if d<0.001 then h.lastTrace.position=copy(from); return copy(from) end
        local steps=math.min(100,math.max(1,math.ceil(d/0.2))); local last=copy(from)
        for i=1,steps do
            local fraction=i/steps
            local p=h.surface({from[1]+(to[1]-from[1])*fraction,last[2],from[3]+(to[3]-from[3])*fraction})
            if not p or math.abs(p[2]-last[2])>(h.actor and h.actor.stepHeight or 0.45)+0.02 then
                h.lastTrace.reason=not p and h.lastSurface.reason or "surface height discontinuity"
                h.lastTrace.surface=h.lastSurface; h.lastTrace.position=copy(last)
                return last
            end
            last=p
        end
        h.lastTrace.position=copy(last)
        return last
    end
    function h.wallTrace(from,to)
        local point=h.trace(from,to)
        -- An unseen tile is a visibility boundary, not evidence of a wall.
        local reason=h.lastTrace.reason
        if reason=="blocked navigation tile" or reason=="surface height discontinuity" then return point end
        if reason=="no navigation tile" or reason=="no walkable navigation tile" then
            -- A missing grid tile can be a wall or open space beyond an edge.
            -- Probe just beyond the last ground point; do not sound a void as a wall.
            local d=distance(from,to)
            if d>0.001 then
                local reach=math.min(d,distance(from,point)+1)
                local ok,hit=pcall(Ext.Level.RaycastClosest,
                    {from[1],from[2]+0.6,from[3]},
                    {from[1]+(to[1]-from[1])*reach/d,from[2]+0.6,from[3]+(to[3]-from[3])*reach/d},5,0xC10,0,0)
                if ok and hit and math.abs(hit.Normal[2])<0.7 then return {hit.Position[1],from[2],hit.Position[3]} end
            end
        end
        return nil
    end
    function h.path(from,to,entity,target)
        local began=h.time()
        local path=Ext.Level.BeginPathfindingImmediate(entity,to)
        if not path then h.lastPath={from=copy(from),to=copy(to),reason="path allocation failed"}; return nil end
        local ok,result=pcall(function()
            -- Keep the game's entity approach calculation for an object.
            -- Bare ground needs the precise coordinate query instead.
            if target then path.Target=target
            else path.CloseEnoughMin=0; path.CloseEnoughMax=0.25 end
            local found=Ext.Level.FindPath(path)
            local nodes={}; for _,node in ipairs(path.Nodes) do nodes[#nodes+1]=copy(node.Position) end
            local endpoint=nodes[#nodes]
            local gap=endpoint and distance(endpoint,to)
            local atDestination=endpoint and (target and math.abs(endpoint[2]-to[2])<0.6 or not target and gap<0.6)
            local reached=found==true and path.DestinationReached==true and atDestination
            h.lastPath={from=copy(from),to=copy(to),found=found,destinationReached=path.DestinationReached,
                searchComplete=path.SearchComplete,errorCause=path.ErrorCause,nodes=#nodes,endpoint=endpoint,gap=gap,
                targetAdjusted=copy(path.TargetAdjusted),sourceAdjusted=copy(path.SourceAdjusted),
                targetEntity=target and uuid(target),
                closeEnoughMin=path.CloseEnoughMin,closeEnoughMax=path.CloseEnoughMax,reached=reached==true}
            local cost=0; local last=from
            for _,p in ipairs(nodes) do cost=cost+distance(last,p); last=p end
            -- Keep geometric distance separate from authoritative movement cost;
            -- the game controller owns difficult-terrain, jump and action costs.
            return {reached=reached==true,cost=cost,nodes=nodes,destination=endpoint,straight=#nodes<=2 and reached==true}
        end)
        Ext.Level.ReleasePath(path)
        if not ok then h.lastPath={from=copy(from),to=copy(to),reason=tostring(result)} end
        h.lastPath.durationMs=(h.time()-began)*1000
        return ok and result or nil
    end
    local function record(entity,id,kind)
        local position=_G.Nav.positionOf(entity)
        if not position then return nil end
        local components=_G.Nav.compSet(entity) or {}
        if components["eoc::inventory::MemberComponent"] and component(entity,"InventoryMember")
            and soft(function() return entity.InventoryMember.Inventory end)~=nil then return nil end
        if kind=="visible" then
            -- A sighted player can only act on an item the game lets them hover and use:
            -- one with a use action, one they can move or pick up, a container, door,
            -- ladder or exit. Wall growths, set dressing and an item's destroyed husk
            -- (Nautiloid, 2026-11-20: salt tubers 5-12 m up the walls, an unnamed object
            -- on the player, the exploded brine pool) offer nothing, so they are not listed.
            local isItem=components["ecl::Item"] or components.ClientItem
            if isItem and (components.InteractionDisabled or components["eoc::item_template::DestroyedComponent"]
                or not (components.UseAction or components["eoc::item_template::CanMoveComponent"] or components.Ladder
                    or components.IsDoor or components.Door or components["eoc::item::PortalComponent"] or components.ItemPortal
                    or components.LevelTransition or components.Trap or components.CanInteract
                    or components["eoc::inventory::OwnerComponent"] or components.InventoryOwner)) then
                return nil
            end
            if components.IsDoor or components.Door then kind="doors"
            elseif components["eoc::item::PortalComponent"] or components.ItemPortal or components.LevelTransition then kind="exits"
            elseif components.Trap then kind="traps"
            elseif components["eoc::inventory::OwnerComponent"] or components.InventoryOwner then kind="containers"
            elseif components.CanInteract or components.UseAction then kind="objects"
            elseif components["ecl::Item"] or components.ClientItem then kind="items"
            elseif components["ecl::Character"] or components.ClientCharacter then
                kind=component(entity,"Death") and "corpses" or "neutrals"
            else return nil end
        end
        local name=_G.Nav.nameOf(entity) or h.translate("World" .. kind, kind)
        local health=component(entity,"Health")
        local state=h.states and h.states[id]
        -- The game's own container marks (WorldTooltips.xaml, ContainerState): "Empty" once
        -- opened with nothing left, "*" while never opened. Opened and still holding loot is
        -- unmarked. Contents are only trusted once opened: an unopened container may not have
        -- replicated them to the client yet.
        local contents
        if kind=="containers" or kind=="corpses" then
            if components.HasOpened or components["eoc::item::HasOpenedComponent"] then
                local items=_G.Nav.contentsOf and soft(function() return _G.Nav.contentsOf(entity) end)
                if type(items)=="table" and #items==0 then contents="empty" end
            else
                contents="unsearched"
            end
        end
        return {id=id,entity=entity,position=position,name=name,kind=kind,visible=true,
            open=type(state)=="table" and state.open or nil,
            closed=type(state)=="table" and state.open==false or nil,
            locked=type(state)=="table" and state.locked==true or nil,contents=contents,
            poi=components["eoc::item::MapMarkerStyleComponent"]==true or components.MapMarkerStyle==true,
            health=health and soft(function() return h.format("PositionOf", "%s of %s", health.Hp, health.MaxHp) end)}
    end
    function h.resolve(id,actor)
        local marker=h.markers[id]
        if marker and marker.kind=="unexplored" then
            -- An opening lies at the edge of the fog, beyond what the party sees now, so the
            -- sight gate of h.surface does not apply: a sighted player can click it on the map
            -- or at the edge of the screen. It stays valid while the AI grid has walkable ground.
            if actor and actor.context==h.scene and api.SampleSurface(marker.position) then return marker end
            return nil
        end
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
    -- The fog-of-war frontier (a11y-world-frontier), cached for key-press bursts. Walkable
    -- ground is the AI grid only: unexplored ground is never given away as seen.
    function h.frontier(center,range,actor)
        local now=h.time()
        local cache=h.frontierCache
        if cache and now-cache.at<2 and distance(cache.center,center)<2 and cache.range==range then return cache.openings end
        local openings={}
        local ok,shroud,reason=pcall(api.GetShroud)
        if not ok then shroud,reason=nil,tostring(shroud) end
        if shroud and _G.WorldFrontier then
            openings=_G.WorldFrontier.compute(shroud,function(point)
                local p=api.SampleSurface(point); return p and copy(p) or nil
            end,center,range)
        end
        -- Where the party stands on the shroud grid, for checking its coordinates live.
        local probe={reason=reason,openings=#openings}
        if shroud and (not h.frontierLogged or now-h.frontierLogged>10) then
            -- The grid is in AI tile units (0.5 m); see a11y-world-frontier.
            local tile=_G.WorldFrontier and _G.WorldFrontier.TILE or 0.5
            local col=math.floor((center[1]/tile-shroud.MinX)*shroud.Scale); local row=math.floor((center[3]/tile-shroud.MinZ)*shroud.Scale)
            local value=col>=0 and row>=0 and col<shroud.Width and row<shroud.Height
                and shroud.Cells:byte(row*shroud.Width+col+1) or nil
            local explored=0
            for i=1,#shroud.Cells do if shroud.Cells:byte(i)>=128 then explored=explored+1 end end
            probe.grid={scale=shroud.Scale,min={shroud.MinX,shroud.MinZ},max={shroud.MaxX,shroud.MaxZ},
                size={shroud.Width,shroud.Height},explored=explored}
            probe.cursor={position=copy(center),cell={col,row},value=value}
            probe.subgrid=soft(function()
                local s=api.GetSubgridInfo(center)
                return s and {translate=copy(s.Translate),platform=copy(s.RelativePlatformPosition),active=s.IsActive}
            end)
        end
        if not h.frontierLogged or now-h.frontierLogged>10 then h.frontierLogged=now; h.diagnostic("frontier",probe) end
        h.frontierCache={at=now,center=copy(center),range=range,openings=openings}
        return openings
    end
    function h.scan(center,range,actor)
        if h.time()-h.sightAt>1.2 then return nil end
        local out={}; local surfaces={}; h.surfaces={}; h.markers={}
        for id in pairs(h.visible) do
            local item=h.resolve(id,actor)
            if item and distance(center,item.position)<=range then out[#out+1]=item end
        end
        -- Unexplored openings come from the game's own fog of war (a11y-world-frontier).
        for _,opening in ipairs(h.frontier(center,range,actor)) do
            local marker={id=opening.id,position=opening.position,name=h.translate("UnexploredBoundary", "Unexplored boundary"),
                kind="unexplored",visible=true,cells=opening.cells}
            out[#out+1]=marker; h.markers[marker.id]=marker
        end
        -- Hazardous surfaces on the seen ground around the cursor (eight bearings).
        for i=0,7 do
            local r=i*math.pi/4; local last=copy(center)
            for d=0.5,math.min(range,20),0.5 do
                local point={center[1]+math.sin(r)*d,last[2],center[3]+math.cos(r)*d}
                local p,key,ground,cloud=api.SampleSurface(point)
                if not p or math.abs(p[2]-last[2])>0.45 then break end
                if not h.surface(point) then break end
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
        end
        for _,entry in pairs(surfaces) do out[#out+1]=entry; h.surfaces[entry.id]=entry end
        return out
    end
    function h.act(actor,point,target,moveOnly)
        if actor.context~=h.scene then return false,h.translate("TargetNoLongerAvailable", "Target no longer available") end
        local ok,detail=api.ActAt(actor.entity,point,target,moveOnly)
        h.diagnostic("controller-action",{accepted=ok,reason=detail,moveOnly=moveOnly,target=target and uuid(target),
            actor=actor.id,from=copy(actor.position),to=copy(point)})
        return ok,moveOnly and h.translate("MovementUnavailable", "Movement unavailable")
            or h.translate("InteractionUnavailable", "Interaction unavailable")
    end
    function h.inspect(item)
        local fresh=h.resolve(item.id,h.actor)
        if not fresh or not fresh.entity then return false end
        local ok,detail=api.ActAt(h.actor.entity,fresh.position,fresh.entity,false,true)
        h.diagnostic("controller-inspect",{accepted=ok,reason=detail,target=fresh.id})
        return ok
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
        local controller=soft(function() return h.actor.entity.ClientCharacter.InputController end)
        local task=controller and soft(function() return controller.RunningTask end)
        local action=controller and {runningTask=task and soft(function() return tostring(task.TaskType) end),
            taskReady=task and soft(function() return task.Ready end),
            taskFlags=task and soft(function() return tostring(task.Flags) end),
            newTaskStarted=soft(function() return controller.IsNewTaskStarted end)}
        return {sightReady=h.time()-h.sightAt<=1.2,visibleEntities=count,knownTiles=h.knownCount,scene=h.scene,reason=h.reason,
            terrainMode=h.terrainAvailable==false and "bounded physics visibility" or "observer viewshed",sightRange=h.sightRange,
            audio={running=running,error=err},action=action}
    end
    return h
end
return M
