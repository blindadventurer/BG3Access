local root=assert(arg[1]); local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local now=1000; local widgets={{name="HotBar",visible=true}}; local keyboard=true
local entities={}; local requests,reads,actions,files={},{},{},{}
local function entity(id,p,components)
    local e={Uuid={EntityUuid=id},Transform={Transform={Translate=p}},Level={LevelName="A"},
        ClientCharacter={Flags="Active"},_components=components or {}}
    function e:GetAllComponentNames() local out={}; for k in pairs(self._components) do out[#out+1]=k end; return out end
    entities[id]=e; return e
end
local player=entity("player",{0,0,0},{["ecl::Character"]=true})
player.ServerCharacter={UserID=7}; player.ActionResources={Resources={movement={{Amount=9}}}}
local item=entity("item",{0,0,2},{["ecl::Item"]=true})
local upper=entity("upper",{0,6,0},{["ecl::Character"]=true,["esv::Character"]=true})
local hidden=entity("hidden",{0,0,1},{["ecl::Item"]=true})
local sight=entity("sight",{0,0,0})
player.SightData={SightUuid="sight"}
sight.ServerViewshedParticipant={CanSee={item,upper}}
sight.ServerAiGridViewshed={Viewshed={[3]={[0]={{X=0,Y=0},{X=0,Y=1}}}}}
local path={InUse=true,DestinationReached=true,Nodes={{Position={0,0,2}}}}
local released=0; local throwPath=false; local failPath=false
local fire=false
Ext={
    Utils={MonotonicTime=function() return now end,PrintWarning=function() end},
    Entity={Get=function(id) reads[#reads+1]=id; return entities[id] end},
    StaticData={GetAll=function() return {"movement"} end,Get=function() return {Name="Movement"} end},
    IO={LoadFile=function(name) files[#files+1]=name; if name:find(".wav",1,true) then return "wav" end end,SaveFile=function() end},
    Json={Stringify=function(t) return t end,Parse=function(t) return t end},
    Net={PostMessageToServer=function(channel,request) requests[#requests+1]=request end},
    Navigation={CanOwnInput=function() return keyboard end,SetInputContext=function() end,ResetInput=function() end,
        SetAudioActive=function() end,StopAudio=function() end,SetTone=function() end,PlayCue=function() return true end,
        SetLoopCue=function() return true end,GetAudioStatus=function() return true,0 end,
        PollInput=function() end,GetHeldInput=function() return {} end,
        SampleSurface=function(p)
            local y=p[2]>3 and 6 or 0
            return {p[1],y,p[3]},p[3]>2 and "3:0:99" or (y==6 and "4:0:0" or "3:0:0"),fire and "Fire" or "None","None"
        end,
        GetSurfaceTemplates=function() return {{SurfaceType="Fire",DisplayName={Handle="fire"},Description={Handle="burning"}}} end,
        ActAt=function(...) actions[#actions+1]={...}; return true end},
    Level={GetHeightsAt=function() return {0,6} end,BeginPathfindingImmediate=function() return path end,
        FindPath=function() if throwPath then error("path error") end; return not failPath end,
        ReleasePath=function(p) check(p==path,"release exact path allocation"); released=released+1 end},
    Loca={GetTranslatedString=function(handle) return "Localized "..handle end},
}
_G.Nav={me=function() return player end,positionOf=function(e) return e.Transform.Transform.Translate end,
    nameOf=function(e) return e.Uuid.EntityUuid end,compSet=function(e) return e._components end,
    say=function() end,placeOf=function() return "Localized place" end,levelName=function() return "Localized level" end}
_G.A11y={unmarkup=function(t) return t end}
_G.Lang={t=function(key, fallback) return fallback or key end,
    f=function(_, fallback, ...) return string.format(fallback, ...) end,lang="en"}
local contextMenuOpen=false
_G.Pad={findWidgets=function() return widgets end,readerScope=function() return "world" end,editing=false,
    contextPopup=function() return contextMenuOpen end}
_G.GraphUI={owns=function() return false end}
Osi={IsEnemy=function(_,id) return id=="upper" and 1 or 0 end,IsAlly=function() return 0 end}
local Server=module("a11y-world-server")
local snapshot=Server.snapshot(player,7,1)
check(snapshot and snapshot.entities.upper=="enemies" and snapshot.entities.item=="visible","server follows actual sight entity and relations")
check(not snapshot.entities.hidden and #snapshot.tiles==2,"server sends visible entities and tiles only")
check(not Server.snapshot(player,8,1),"another user's controlled character cannot be queried")
local Host=module("a11y-world-host"); local h=Host.new(); local actor=h.context()
check(actor and actor.movement==9 and #requests==1,"adapter discovers controlled actor and game movement resource")
contextMenuOpen=true
check(not h.context() and h.reason=="context menu open","open context popup blocks world navigation")
contextMenuOpen=false
check(not h.surface({0,0,0}),"terrain is unavailable before the game sight snapshot")
check(h.accept(snapshot),"matching sight snapshot accepted")
local scan=h.scan({0,0,0},10,actor)
local seen={}; for _,entry in ipairs(scan) do seen[entry.id]=true end
check(seen.item and seen.upper and not seen.hidden,"scan includes visible items and upper floor only")
local queriedHidden=false; for _,id in ipairs(reads) do if id=="hidden" then queriedHidden=true end end
check(not queriedHidden,"scanner never resolves a hidden entity")
check(h.surface({0,0,0}) and not h.surface({0,6,0}),"known-ground lookup distinguishes overlapping subgrids")
local ground=h.trace({0,0,0},{0,0,5}); check(ground[3]<=2,"trace stops at boundary of seen ground")
check(not h.accept({actor="other",sequence=1,entities={},tiles={}}),"sight snapshot cannot cross actors")
check(not h.accept({actor="player",sequence=0,entities={},tiles={}}),"old snapshot cannot overwrite newer sight")
check(h.path({0,0,0},{0,0,2},player).reached,"complete 3D path accepted")
check(not h.path({0,0,0},{0,6,2},player).reached,"horizontal overlap never promotes a failed floor endpoint")
path.DestinationReached=false; check(not h.path({0,0,0},{0,0,2},player).reached,"partial destination rejected")
throwPath=true; check(not h.path({0,0,0},{0,0,2},player) and released==4,"exception still releases path allocation")
throwPath=false; path.DestinationReached=true
check(h.act(actor,{0,0,2},item,false) and #actions==1,"action uses native controller adapter")
item.ClientItem={Template={Description={Handle={Handle="description"}}}}
check(h.description({id="item"})=="Localized description","description uses game template localization")
check(h.place({0,0,0})=="Localized place","place adapter returns localized text, not the authored row")
fire=true; scan=h.scan({0,0,0},5,actor)
local hazard; for _,entry in ipairs(scan) do if entry.kind=="hazards" then hazard=entry end end
check(hazard and hazard.name=="Localized fire" and h.description(hazard)=="Localized burning","known hazardous surface uses game template text")
fire=false; check(not h.resolve(hazard.id,actor),"expired hazardous surface rechecked before action")
h.cue("door",0.5,0,1); check(files[#files]:find("interactables/door.wav",1,true),"original category sound path loaded")
now=2400; h.context(); check(not h.resolve("item",actor),"expired sight does not expose old entities")
_G.Pad.editing=true; check(not h.context(),"text editing yields input"); _G.Pad.editing=false
widgets={{name="WorldContextMenu",visible=true}}
check(h.context(),"persistent context-menu widget with no open popup does not block navigation")
contextMenuOpen=true; check(not h.context(),"open vanilla context menu yields input"); contextMenuOpen=false
widgets={{name="HotBar",visible=true}}; player.ClientCharacter.Flags="InDialog"; check(not h.context(),"dialog flag yields even with HUD widgets")
player.ClientCharacter.Flags="Active"; keyboard=false; check(not h.context(),"controller and background mode yield input")
keyboard=true; player.Level.LevelName="B"; h.context(); check(not h.surface({0,0,0}),"scene change forgets old terrain")
check(not h.accept(snapshot),"delayed reply cannot cross a scene even for the same actor")
check(h.status().audio.running==true,"native audio status is exposed for diagnosis")
print("World host: "..checks.." visibility, ownership, terrain, route and localization checks passed")
