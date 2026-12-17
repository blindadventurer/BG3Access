local root=assert(arg[1]); local checks=0
_P=function() end
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local now=1000; local keyboard=true
local function node(kind,props,children) return {Type=kind,props=props or {},children=children or {}} end
local popup=node("ls.ContextMenu",{IsOpen=false,HasItems=false})
local contextWidget=node("ls.UIWidget",{Name="WorldContextMenu",IsVisible=true},
    {node("ls.LSEntityObject",{Name="WorldContextEntity",ContextMenu=popup})})
local hud={}
for _,name in ipairs({"HudIndicator","OverheadInfo","Minimap","TurnModeInfo","TargetInfo","CombatLog",
    "CombatantsOverlay","WorldTooltips","HotBar","PlayerPortraits","AlwaysOnTopOverlay","CursorText",
    "PassiveRoll","Overlay","NotificationWidget","DragAndDropPreview","ScreenFade","ScreenFade","CrossplayOverlay"}) do
    hud[#hud+1]=node("ls.UIWidget",{Name=name,IsVisible=true})
end
hud[#hud+1]=contextWidget
local canvas=node("Canvas",{},hud)
local inputContext,inputChords,inputQueue,spoken=nil,{}, {},{}
local entities={}; local requests,reads,actions,files,reports={},{},{},{},{}
local function entity(id,p,components)
    local e={Uuid={EntityUuid=id},Transform={Transform={Translate=p}},Level={LevelName="A"},
        ClientCharacter={Flags="Active"},_components=components or {}}
    function e:GetAllComponentNames() local out={}; for k in pairs(self._components) do out[#out+1]=k end; return out end
    entities[id]=e; return e
end
local player=entity("player",{0,0,0},{["ecl::Character"]=true})
player.ServerCharacter={UserID=65537}; player.ActionResources={Resources={movement={{Amount=9}}}}
local item=entity("item",{0,0,2},{["ecl::Item"]=true,UseAction=true})
-- Set dressing: an item with no use action that cannot be moved, as a sighted player cannot act on it.
local scenery=entity("scenery",{0,0,3},{["ecl::Item"]=true})
local upper=entity("upper",{0,6,0},{["ecl::Character"]=true,["esv::Character"]=true})
local hidden=entity("hidden",{0,0,1},{["ecl::Item"]=true})
local door=entity("door",{1,0,0},{["ecl::Item"]=true,["eoc::item::DoorComponent"]=true,Door=true,["eoc::lock::LockComponent"]=true})
local openDoor=entity("openDoor",{2,0,0},{["ecl::Item"]=true,["eoc::item::DoorComponent"]=true,Door=true})
local chest=entity("chest",{1,0,1},{["ecl::Item"]=true,InventoryOwner=true})
local looted=entity("looted",{1,0,2},{["ecl::Item"]=true,InventoryOwner=true,HasOpened=true})
-- Bodies: one with no inventory at all (nothing to search), one never searched.
local bareBody=entity("bareBody",{2,0,2},{["ecl::Character"]=true}); bareBody.Death={}
local lootBody=entity("lootBody",{2,0,3},{["ecl::Character"]=true,["esv::Character"]=true,InventoryOwner=true}); lootBody.Death={}
player.SightData={SightUuid="player-sight",Sight=18.5}
player.ServerViewshedParticipant={CanSee={}}
player.SightEntityViewshed={Viewshed={"item-sight","scenery-sight","upper-sight","removed-sight","door-sight","openDoor-sight","chest-sight","looted-sight","bareBody-sight","lootBody-sight"}}
player.ServerAiGridViewshed={Viewshed={[3]={[0]={{X=0,Y=0},{X=0,Y=1}}}}}
local aggregate={ServerSightAggregatedData={Entities={
    ["item-sight"]={Entity=item,EntityUuid="item",IsCharacter=false},
    ["scenery-sight"]={Entity=scenery,EntityUuid="scenery",IsCharacter=false},
    ["upper-sight"]={Entity=upper,EntityUuid="upper",IsCharacter=true},
    ["hidden-sight"]={Entity=hidden,EntityUuid="hidden",IsCharacter=false},
    ["door-sight"]={Entity=door,EntityUuid="door",IsCharacter=false},
    ["openDoor-sight"]={Entity=openDoor,EntityUuid="openDoor",IsCharacter=false},
    ["chest-sight"]={Entity=chest,EntityUuid="chest",IsCharacter=false},
    ["looted-sight"]={Entity=looted,EntityUuid="looted",IsCharacter=false},
    ["bareBody-sight"]={Entity=bareBody,EntityUuid="bareBody",IsCharacter=false},
    ["lootBody-sight"]={Entity=lootBody,EntityUuid="lootBody",IsCharacter=false}}}}
local path={InUse=true,DestinationReached=true,Nodes={{Position={0,0,2}}}}
local released=0; local throwPath=false; local failPath=false
local rayBlocked,rayFail,rayCalls=false,false,0
local rayTransparent,rayFloor,rayOpaqueBehind=false,false,false
local fire=false
-- The party's avatar names the seen list's file (one per playthrough).
avatars={{Uuid={EntityUuid="hero"}}}
Ext={
    Utils={MonotonicTime=function() return now end,PrintWarning=function() end},
    Entity={Get=function(id) reads[#reads+1]=id; return entities[id] end,
        GetAllEntitiesWithComponent=function(kind)
            if kind=="Avatar" then return avatars or {} end
            return kind=="ServerSightAggregatedData" and {aggregate} or {}
        end},
    StaticData={GetAll=function() return {"movement"} end,Get=function() return {Name="Movement"} end},
    IO={LoadFile=function(name) files[#files+1]=name; if name:find(".wav",1,true) then return "wav" end end,
        SaveFile=function(name,data) reports[name]=data end},
    Json={Stringify=function(t) return t end,Parse=function(t) return t end},
    Net={PostMessageToServer=function(channel,request) requests[#requests+1]=request end},
    ClientUI={GetRoot=function() return canvas end},
    Navigation={CanOwnInput=function() return keyboard end,
        SetInputContext=function(context,chords) inputContext=context; inputChords=chords end,
        ResetInput=function() inputContext=nil; inputChords={}; inputQueue={} end,
        SetAudioActive=function() end,StopAudio=function() end,SetTone=function() end,PlayCue=function() return true end,
        SetLoopCue=function() return true end,GetAudioStatus=function() return true,0 end,
        PollInput=function() local event=table.remove(inputQueue,1); if event then return table.unpack(event) end end,
        GetHeldInput=function() return {} end,
        SampleSurface=function(p)
            local y=p[2]>3 and 6 or 0
            local key=math.abs(p[1])>30 and "3:100:100" or p[3]>2 and "3:0:99" or (y==6 and "4:0:0" or "3:0:0")
            return {p[1],y,p[3]},key,fire and "Fire" or "None","None"
        end,
        GetSurfaceTemplates=function() return {{SurfaceType="Fire",DisplayName={Handle="fire"},Description={Handle="burning"}}} end,
        ActAt=function(...) actions[#actions+1]={...}; return true end},
    Level={GetHeightsAt=function() return {0,6} end,BeginPathfindingImmediate=function()
            path.Target=nil; path.CanUseLadders=false; path.CloseEnoughMin=0.5; path.CloseEnoughMax=3.5; return path end,
        RaycastAll=function(from,to,physics,include,exclude)
            rayCalls=rayCalls+1
            check(physics==5 and include==0xC10 and exclude==0,"visibility rays retain all scenery, item and floor hits for classification")
            if rayFail then error("physics unavailable") end
            local hits={Positions={},Normals={},PhysicsGroup={}}
            if rayBlocked then
                hits.Positions[1]=to; hits.Normals[1]=rayFloor and {0,1,0} or {1,0,0}
                hits.PhysicsGroup[1]=rayTransparent and "PhysicsGroupFlags(Scenery,CanSeeThrough2)" or "PhysicsGroupFlags(Scenery)"
            end
            if rayOpaqueBehind then
                hits.Positions[2]=to; hits.Normals[2]={1,0,0}; hits.PhysicsGroup[2]="PhysicsGroupFlags(Scenery)"
            end
            return hits
        end,
        FindPath=function() if throwPath then error("path error") end; return not failPath end,
        ReleasePath=function(p) check(p==path,"release exact path allocation"); released=released+1 end},
    Loca={GetTranslatedString=function(handle) return "Localized "..handle end},
}
_G.Nav={me=function() return player end,positionOf=function(e) return e.Transform.Transform.Translate end,
    nameOf=function(e) return e.Uuid.EntityUuid end,
    -- Every entity the game has loaded carries its level; one still streaming in has none yet.
    compSet=function(e)
        local set={}; for k,v in pairs(e._components) do set[k]=v end
        if not e._loading then set["ls::LevelComponent"]=true end
        return set
    end,
    contentsOf=function(e) return e==looted and {} or {{name="loot"}} end,
    say=function(text) spoken[#spoken+1]=text end,placeOf=function() return "Localized place" end,levelName=function() return "Localized level" end}
_G.A11y=module("a11y-menu")
_G.A11y.props=function(object) return object.props end
_G.A11y.kids=function(object) return object.children,#object.children end
_G.A11y.realType=function(object) return object.Type end
_G.A11y.splitToString=function(kind) return kind,"" end
_G.A11y.unmarkup=function(t) return t end
_G.Lang={t=function(key, fallback) return fallback or key end,
    f=function(_, fallback, ...) return string.format(fallback, ...) end,lang="en"}
_G.Pad=module("a11y-pad")
_G.GraphUI={owns=function() return false end}
-- Shadowheart's rune in the Dead Thrall: a story item inside a body's inventory.
local rune=entity("rune",{2,0,3},{["ecl::Item"]=true})
lootBody.InventoryOwner={Inventories={{InventoryContainer={Items={[0]={Item=rune}}}}}}
Osi={IsEnemy=function(_,id) return id=="upper" and 1 or 0 end,IsAlly=function() return 0 end,
    IsOpened=function(id) return id=="openDoor" and 1 or 0 end,IsLocked=function(id) return id=="door" and 1 or 0 end,
    IsDead=function(id) return (id=="lootBody" or id=="bareBody") and 1 or 0 end,
    IsStoryItem=function(id) return id=="rune" and 1 or 0 end}
local Server=module("a11y-world-server")
local snapshot=Server.snapshot(player,65536,1)
check(snapshot and snapshot.entities.upper=="enemies" and snapshot.entities.item=="visible","server maps observer sight GUIDs to actual visible entities and relations")
check(not snapshot.entities.hidden and #snapshot.tiles==2,"server sends visible entities and tiles only")
-- An enemy who sneaks (the SNEAKING status) or is invisible is not seen by a sighted player:
-- the scanner must not give an ambush away (2026-11-30).
Osi.HasActiveStatus=function(id,status) return id=="upper" and status=="SNEAKING" and 1 or 0 end
local sneaky=Server.snapshot(player,65536,1)
check(sneaky and not sneaky.entities.upper and sneaky.entities.item=="visible","a sneaking enemy is left out of sight")
Osi.HasActiveStatus=nil
Osi.IsInvisible=function(id) return id=="upper" and 1 or 0 end
local unseen=Server.snapshot(player,65536,1)
check(unseen and not unseen.entities.upper,"an invisible enemy is left out of sight")
Osi.IsInvisible=nil
-- What the party sees, not only the controlled character (2026-12-08): a companion's viewshed on
-- the same level adds to the snapshot, one on another level does not, and the hiding rules hold
-- for it all.
local companion=entity("companion",{60,0,0},{["ecl::Character"]=true})
companion.SightEntityViewshed={Viewshed={"companionSees-sight"}}
local wanderer=entity("wanderer",{90,0,0},{["ecl::Character"]=true}); wanderer.Level={LevelName="B"}
wanderer.SightEntityViewshed={Viewshed={"wandererSees-sight"}}
aggregate.ServerSightAggregatedData.Entities["companionSees-sight"]={Entity=entity("companionSees",{70,0,0},{["ecl::Item"]=true})}
aggregate.ServerSightAggregatedData.Entities["wandererSees-sight"]={Entity=entity("wandererSees",{95,0,0},{["ecl::Item"]=true})}
Osi.DB_PartyMembers={Get=function() return {{"player"},{"companion"},{"wanderer"}} end}
local shared=Server.snapshot(player,65536,1)
check(shared and shared.entities.companionSees=="visible" and shared.entities.item=="visible",
    "a companion's sight on this level joins the controlled character's")
check(not shared.entities.wandererSees,"a party member on another level adds nothing")
-- No level to read (a level change): two unknown levels are not one, so no companion is merged.
local playerLevel,companionLevel=player.Level,companion.Level
player.Level=nil; companion.Level=nil
local unknown=Server.snapshot(player,65536,1)
check(unknown and unknown.entities.item=="visible" and not unknown.entities.companionSees,
    "with no level to read, the controlled character's own sight stands alone")
player.Level,companion.Level=playerLevel,companionLevel
Osi.DB_PartyMembers=nil
check(snapshot.states.lootBody and snapshot.states.lootBody.storyInside and not snapshot.states.lootBody.story
    and snapshot.entities.lootBody=="corpses","server marks a body holding a story item with the game's own flag")
check(not snapshot.states.bareBody and not (snapshot.states.chest and snapshot.states.chest.storyInside),
    "bodies and containers without a story item carry no mark")
check(not Server.snapshot(player,131072,1),"another peer's controlled character cannot be queried")
check(not Server.snapshot(player,65538,1),"another explicit player slot cannot query this character")
check(Server.snapshot(player,65537,1),"the owning player slot can query its character")
check(not Server.snapshot(player,0xffff0000,1),"unassigned network user is rejected")
local grid=player.ServerAiGridViewshed; player.ServerAiGridViewshed=nil
local noGrid=Server.snapshot(player,65536,1)
check(noGrid and not noGrid.terrainAvailable and #noGrid.tiles==0 and noGrid.sightRange==18.5,
    "missing observer ground viewshed stays explicit and does not import a light's terrain")
player.ServerAiGridViewshed=grid
local Host=module("a11y-world-host"); local h=Host.new(); local actor=h.context()
check(_G.Pad.readerScope(_G.Pad.findWidgets())=="world","actual gameplay classifier recognizes the complete live keyboard HUD")
check(actor and actor.movement==9 and #requests==1,"adapter discovers controlled actor and game movement resource")
check(not _G.Pad.contextPopup(_G.Pad.findWidgets()),"visible context-menu container with closed popup remains world HUD")
popup.props.IsOpen=true
check(not h.context() and h.reason=="context menu open","open context popup blocks world navigation")
popup.props.IsOpen=false
check(not h.surface({0,0,0}),"terrain is unavailable before the game sight snapshot")
check(h.accept(snapshot),"matching sight snapshot accepted")
local scan=h.scan({0,0,0},10,actor)
local seen={}; for _,entry in ipairs(scan) do seen[entry.id]=true end
check(seen.item and seen.upper and not seen.hidden,"scan includes visible items and upper floor only")
check(not seen.scenery,"scan leaves out set dressing a sighted player cannot act on")
-- A fixed item an attack can target and that has health is breakable (a cage's weak bottom,
-- live 2026-11-30); one that can be picked up stays what it was.
do
    local plain=scenery._components
    scenery._components={["ecl::Item"]=true,Health=true,CanBeTargeted=true}; scenery.Health={Hp=5,MaxHp=5}
    h.forgetFacts("scenery") -- in the game a changed component drops the kept facts (an event, or the timeout)
    local found; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="scenery" then found=entry end end
    check(found and found.kind=="objects" and found.breakable and found.health,"a breakable object is listed as one that can be broken")
    scenery.Health.Hp=0; found=nil
    for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="scenery" then found=entry end end
    check(not found,"a broken one is not")
    scenery._components={["ecl::Item"]=true,Health=true,CanBeTargeted=true,["eoc::item_template::CanMoveComponent"]=true}
    h.forgetFacts("scenery")
    scenery.Health.Hp=5; found=nil
    for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="scenery" then found=entry end end
    check(found and found.kind=="items" and not found.breakable,"an item one can pick up stays an item")
    scenery._components=plain; scenery.Health=nil
    h.forgetFacts("scenery")
end
-- An entity's components and name are kept between scans; the timeout reads them anew and logs
-- a change no event had dropped them for; before speaking an object is read anew (2026-12-07).
do
    local compSet=_G.Nav.compSet; local reads=0
    _G.Nav.compSet=function(e) reads=reads+1; return compSet(e) end
    h.scan({0,0,0},10,actor); local first=reads
    h.scan({0,0,0},10,actor)
    check(first>0 and reads==first,"a second scan reads no components again: "..first..", "..reads)
    local plain=scenery._components
    scenery._components={["ecl::Item"]=true,Health=true,CanBeTargeted=true,["eoc::item_template::CanMoveComponent"]=true}
    h.facts.scenery.due=0
    h.scan({0,0,0},10,actor)
    local note=h.diagnostics[#h.diagnostics]
    local added={}; for _,name in ipairs(note.data.added or {}) do added[name]=true end
    check(reads==first+1 and note.kind=="facts-changed-unseen" and added["eoc::item_template::CanMoveComponent"] and added.Health,
        "the timeout reads one entity anew and logs what no event reported")
    scenery._components=plain; h.forgetFacts("scenery")
    local listed; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="item" then listed=entry end end
    listed.name="Old name"
    h.recheck(listed)
    note=h.diagnostics[#h.diagnostics]
    check(note.kind=="facts-stale-on-speech" and note.data.was.name=="Old name" and listed.name~="Old name",
        "an object said with a stale name is read anew, and the difference logged")
    -- One the game is still streaming in (no level component yet) is read anew on every scan.
    scenery._loading=true; h.forgetFacts("scenery"); h.loadingLogged=nil
    h.scan({0,0,0},10,actor); local before=reads
    h.scan({0,0,0},10,actor)
    local loadingNote; for _,d in ipairs(h.diagnostics) do if d.kind=="facts-loading" then loadingNote=d end end
    check(reads==before+1 and not h.facts.scenery.complete and loadingNote and loadingNote.data.notKept>=1,
        "an entity still loading is not kept")
    scenery._loading=nil; h.forgetFacts("scenery")
    _G.Nav.compSet=compSet
end
-- What an object shows (2026-12-08): where a lever stands, from the item scripts' variable or the
-- constellation blackboard; a spring-back lever (its script fires one Event) keeps no position.
do
    local S=module("a11y-world-server")
    local cnst="Cnst.AnimationState.CurrentState"
    Osi.GetVarInteger=function(id,var)
        if var=="CurrentState" then return ({twoState=1,twoStateOff=0,spring=0})[id] end
        if var==cnst then return ({cnstOn=2,cnstMoving=4})[id] end
    end
    Osi.GetVarString=function(id,var) if id=="spring" and var=="Event" then return "null" end end
    check(S.switchOf("twoState")=="on" and S.switchOf("twoStateOff")=="off","a two-position lever says where it stands")
    check(S.switchOf("spring")==nil,"a spring-back lever keeps no position")
    check(S.switchOf("cnstOn")=="on" and S.switchOf("cnstMoving")=="moving","a constellation lever is read from its blackboard")
    check(S.switchOf("plain")==nil and S.noSwitch.plain,"an object with neither variable is marked")
    Osi.GetVarInteger=function() error("asked again") end
    check(S.switchOf("plain")==nil,"and not asked again")
    -- The snapshot carries the position and whether the story moved the object; the raw
    -- reading only when it changed.
    Osi.GetVarInteger=function(id,var) if id=="item" and var=="CurrentState" then return 1 end end
    item.ServerItem={Flags="ServerItemFlags(CanUse,TransformChanged)"}
    local first=S.snapshot(player,65536,1)
    check(first.states.item and first.states.item.switch=="on" and first.states.item.moved and first.states.item.reading,
        "the server sends a lever's position, the moved flag and the reading")
    local again=S.snapshot(player,65536,1)
    check(again.states.item and again.states.item.switch=="on" and not again.states.item.reading,"an unchanged reading is sent once")
    Osi.GetVarInteger,Osi.GetVarString,item.ServerItem=nil,nil,nil
    -- The client: a flame is BURNING, a glow a visual status of the light group, a status the game
    -- names by its name, surface statuses nothing; facing only for a moved object.
    local stats={RUNE_GLOW={StatusEffect="fx",StatusGroups={"SG_Light"},StatusPropertyFlags={"DisablePortraitIndicator"}},
        SHIELD={StatusEffect="fx",DisplayName="hShield;1",StatusPropertyFlags={"DisableOverhead"}},
        WET={StatusEffect="fx",StatusGroups={"SG_Surface"},DisplayName="hWet;1"},
        PLAIN={StatusEffect="fx",StatusPropertyFlags={"DisablePortraitIndicator"}},
        SCRIPT_FLAG={}}
    Ext.Stats={Get=function(id) return stats[id] end}
    local translate=_G.Lang.t
    _G.Lang.t=function(key,fallback) if key=="hShield" then return "Force Curtain" end return translate(key,fallback) end
    _G.Nav.yawOf=function() return math.pi/2,0 end
    item.StatusContainer={Statuses={a="BURNING",b="RUNE_GLOW",c="SHIELD",d="WET",e="SCRIPT_FLAG"}}
    h.states={item={switch="off",moved=true}}
    local function find(id) for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id==id then return entry end end end
    local seenItem=find("item")
    check(seenItem and seenItem.lit and seenItem.glow and not seenItem.effect and seenItem.effects
        and seenItem.effects[1]=="Force Curtain" and #seenItem.effects==1,"a flame, a glow and a named effect are read, a surface status is not")
    check(seenItem.switch=="off" and seenItem.facing=="east","a moved object faces a compass direction, a lever says where it stands")
    item.StatusContainer={Statuses={a="PLAIN"}}; h.states={item={}}
    seenItem=find("item")
    check(seenItem.effect and not seenItem.glow and not seenItem.lit and not seenItem.facing,
        "an unnamed visual status is a visible effect; an unmoved object says no facing")
    -- The game's placeholder name is no name: "%%% EMPTY", or its text in the player's language
    -- ("LEER"), read from the placeholder's handle.
    stats.EMPTY_EN={StatusEffect="fx",DisplayName="hEmptyEn;1"}
    stats.EMPTY_DE={StatusEffect="fx",DisplayName="hEmptyDe;1"}
    _G.Lang.t=function(key,fallback)
        if key=="hEmptyEn" then return "%%% EMPTY" end
        if key=="hEmptyDe" or key=="h03105996g97e4g4308gad08g8676288b9879" then return "LEER" end
        return translate(key,fallback)
    end
    item.StatusContainer={Statuses={a="EMPTY_EN",b="EMPTY_DE"}}
    seenItem=find("item")
    check(seenItem.effect and not seenItem.effects,"the game's placeholder name is not said: "..tostring(seenItem.effects and seenItem.effects[1]))
    item.StatusContainer=nil; h.states={}; Ext.Stats=nil; _G.Lang.t=translate; _G.Nav.yawOf=nil
end
-- A body tells no hit points (always 0); a character at 0 who is not dead is downed, and its
-- 0 is not said either (2026-12-05: Gale dying heard as "0 of 14 health", as a body is).
do
    local function find(id) for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id==id then return entry end end end
    lootBody.Health={Hp=0,MaxHp=12}
    local body=find("lootBody")
    check(body and body.kind=="corpses" and body.health==nil and not body.downed,"a body has no hit points to tell")
    upper.Health={Hp=0,MaxHp=14}
    local down=find("upper")
    check(down and down.downed==true and down.health==nil,"a living character at 0 is downed, without its 0")
    upper.Health.Hp=5
    local up=find("upper")
    check(up and not up.downed and up.health=="5 of 14","one with hit points says them: "..tostring(up and up.health))
    lootBody.Health=nil; upper.Health=nil
end
check(snapshot.states.door.open==false and snapshot.states.door.locked and snapshot.states.openDoor.open
    and not snapshot.states.openDoor.locked and not snapshot.states.chest and not snapshot.states.item,
    "server reports door open/locked state from the game's own queries, for doors and locks only")
local byId={}; for _,entry in ipairs(scan) do byId[entry.id]=entry end
check(byId.door.kind=="doors" and byId.door.closed and byId.door.locked and not byId.door.open,"closed locked door keeps both states")
check(byId.openDoor.open and not byId.openDoor.closed and not byId.openDoor.locked,"open door is open and nothing else")
check(byId.chest.kind=="containers" and byId.chest.contents=="unsearched","never-opened container carries the game's not-explored mark")
check(byId.looted.contents=="empty","opened container with nothing left is empty, as the game's tooltip says")
check(byId.bareBody and byId.bareBody.kind=="corpses" and byId.bareBody.contents=="none",
    "a body with no inventory has nothing to search and is not called unsearched")
check(byId.lootBody and byId.lootBody.contents=="unsearched",
    "a body with an inventory that was never opened stays unsearched")
check(byId.lootBody.storyInside and not byId.chest.storyInside,"the scanner row carries the story-item mark")
-- A body never gets HasOpened; the game's Loot flag 0x2 says it was opened.
do
    local nav=_G.Nav
    _G.Nav=setmetatable({lootOpened=function(e) return e.Loot and (e.Loot.Flags//2)%2==1 end,
        bodyContentsOf=function(e) return e.bodyItems or {} end},{__index=nav})
    lootBody.Loot={Flags=3}; lootBody.bodyItems={}
    local row; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="lootBody" then row=entry end end
    check(row and row.contents=="empty","an opened body with nothing left in any inventory is empty")
    lootBody.bodyItems={{name="crossbow"}}
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="lootBody" then row=entry end end
    check(row and row.contents==nil,"an opened body still wielding a weapon is neither empty nor unsearched")
    lootBody.Loot={Flags=1}
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor)) do if entry.id=="lootBody" then row=entry end end
    check(row and row.contents=="unsearched","a body without the opened flag stays unsearched")
    lootBody.Loot=nil; lootBody.bodyItems=nil; _G.Nav=nav
end
local queriedHidden=false; for _,id in ipairs(reads) do if id=="hidden" then queriedHidden=true end end
check(not queriedHidden,"scanner never resolves a hidden entity")
check(h.surface({0,0,0}) and not h.surface({0,6,0}),"known-ground lookup distinguishes overlapping subgrids")
local ground=h.trace({0,0,0},{0,0,5}); check(ground[3]<=2,"trace stops at boundary of seen ground")
do
    local sent=#requests
    h.storyWanted=true; h.storyRequestedAt=nil; h.requestedAt=-math.huge; h.context()
    local request=requests[#requests]
    check(#requests==sent+1 and request.story==true,"the helper's story request rides on the sight request")
    h.requestedAt=-math.huge; h.context()
    check(requests[#requests].story==nil,"the story list is asked for at most every 3 s")
    local reply=Server.snapshot(player,65536,request.sequence,true)
    check(reply and type(reply.storyItems)=="table","the server answers a story request with the level's list")
    local unlocked=Osi.QuestUpdateIsUnlocked
    Osi.QuestUpdateIsUnlocked=function(_,q,s) return (q=="RES" and s=="FoundRune") and 1 or 0 end
    local steps=Server.snapshot(player,65536,request.sequence,false,{{id="RES",steps={"FindCaptive","FoundRune"}}})
    check(steps and #steps.questSteps==1 and steps.questSteps[1]=="RES/FoundRune","the server answers which asked steps are reached")
    Osi.QuestUpdateIsUnlocked=unlocked
    reply.storyItems={{id="rune",position={1,0,1}}}
    check(h.accept(reply) and h.storyItems and h.storyItems.level==h.level and h.storyItems.list[1].id=="rune",
        "the client keeps the story list for its scene")
    h.storyWanted=nil; h.storyItems=nil
end
-- A move in a fight is the game's own click on the ground (the combat host's moveTo); nothing
-- goes to the server, which walks no fight move and casts nothing.
do
    local sent=#requests
    local savedUI=_G.WorldUI
    local clicked
    _G.WorldUI={combatHost={moveTo=function(point) clicked=point; return true end}}
    check(h.combatMove(actor,{1,0,1}) and clicked and clicked[3]==1 and #requests==sent,
        "a combat move is the combat host's click, not a server request")
    _G.WorldUI=nil
    check(not h.combatMove(actor,{1,0,1}),"without the combat host there is no move")
    _G.WorldUI=savedUI
    check(Server.combatMove==nil and Server.combatUse==nil,"the server has no fight move and no cast")
    -- The walk leg below is walked by the story's own command out of a fight.
    local moved
    Osi.GetPosition=function() return 0,0,0 end
    Osi.CharacterMoveToPosition=function(id,x,y,z,kind) moved={id=id,x=x,z=z,kind=kind} end
    player.TurnBased={IsActiveCombatTurn=false}
    -- A walk leg out of a fight (live 2026-11-30: the controller refused every point): only a
    -- short complete route the server finds again itself, and a stop by PurgeOsirisQueue.
    local ticks={}
    Ext.Events={Tick={Subscribe=function(_,fn) ticks[#ticks+1]=fn; return #ticks end,Unsubscribe=function(_,i) ticks[i]=false end}}
    moved=nil
    check(h.walkMove(actor,{0,0,2}) and requests[#requests].walk[3]==2,"a walk leg is sent to the server")
    check(not Server.walkMove(player,131072,{0,0,2}) and not moved,"a walk leg only for the sender's character")
    player.CombatParticipant={CombatHandle={}}
    check(not Server.walkMove(player,65536,{0,0,2}) and not moved,"no walk leg in a fight")
    player.CombatParticipant=nil
    path.DestinationReached=false
    check(not Server.walkMove(player,65536,{0,0,2}) and not moved,"no walk leg without a complete route")
    path.DestinationReached=true
    check(not Server.walkMove(player,65536,{0,0,9}) and not moved,"no walk leg when the route ends away from the point")
    local nodes=path.Nodes
    path.Nodes={{Position={0,0,30}},{Position={0,0,0}},{Position={0,0,30}},{Position={0,0,2}}}
    check(not Server.walkMove(player,65536,{0,0,2}) and not moved,"no walk leg longer than 45 m of walking")
    path.Nodes=nodes
    check(Server.walkMove(player,65536,{0,0,2}) and moved and moved.z==2 and moved.kind=="Run","a short checked leg is walked")
    local purged
    Osi.PurgeOsirisQueue=function(id) purged=id end
    Osi.GetPosition=function() return 0,0,1 end
    player.CombatParticipant={CombatHandle={}}
    for _,fn in ipairs(ticks) do if fn then fn() end end
    check(purged=="player" and Server.legCombat,"a fight starting during a leg stops it on the server")
    player.CombatParticipant=nil; purged=nil; Osi.GetPosition=function() return 0,0,0 end
    check(h.walkStop(actor) and requests[#requests].stop==true,"a stop is sent to the server")
    check(Server.walkStop(player,65536) and purged=="player","the server stops the walk as the game's scripts do")
    Osi.PurgeOsirisQueue=nil; Ext.Events=nil
    Osi.GetPosition=nil; Osi.CharacterMoveToPosition=nil; player.TurnBased=nil
end
check(not h.accept({actor="other",sequence=1,entities={},tiles={}}),"sight snapshot cannot cross actors")
check(not h.accept({actor="player",sequence=0,entities={},tiles={}}),"old snapshot cannot overwrite newer sight")
check(h.path({0,0,0},{0,0,2},player).reached,"complete 3D path accepted")
check(path.CloseEnoughMin==0 and path.CloseEnoughMax==0.25,
    "coordinate path requests disable the entity interaction stand-off before searching")
check(path.CanUseLadders==true,"coordinate route queries climb ladders")
check(not h.path({0,0,0},{0,6,2},player).reached,"horizontal overlap never promotes a failed floor endpoint")
check(h.lastPath.destinationReached and h.lastPath.gap==6 and not h.lastPath.reached,
    "path diagnostics distinguish a found route from an endpoint on the wrong floor")
path.DestinationReached=false; check(not h.path({0,0,0},{0,0,2},player).reached,"partial destination rejected")
local releasedBefore=released; throwPath=true; check(not h.path({0,0,0},{0,0,2},player) and released==releasedBefore+1,"exception still releases path allocation")
check(h.lastPath.reason:find("path error",1,true),"path query exceptions retain their actual rejection reason")
throwPath=false; path.DestinationReached=true
local approach=h.path({0,0,0},{0,0,4},player,item)
check(approach.reached and approach.destination[3]==2 and path.Target==item,
    "entity approach accepts the game's complete route to its stand-off point")
check(path.CloseEnoughMin==0.5 and path.CloseEnoughMax==3.5,
    "entity approach preserves the game's interaction distance")
check(not h.path({0,0,0},{0,6,4},player,item).reached,
    "entity approach does not accept an endpoint on another floor")
check(path.CanUseLadders==true,"route queries climb ladders like the player's own walk")
check(h.path({0,0,0},{0,2.3,2.7},player,item).reached,
    "entity approach accepts a target raised above its floor within interaction range")
check(not h.path({0,0,0},{0,2.3,2.7},player).reached,"a bare coordinate still needs walkable ground at the point")
local near=h.path({0,0,0},{0,2.3,2.7},player,nil,3)
check(near.reached and near.destination[3]==2 and path.CloseEnoughMax==3,
    "a quest point above the floor is reached at the walkable ground within its radius")
check(not h.path({0,0,0},{0,6,4},player,nil,3).reached,"a quest point on another deck is not reached from this one")
local flatNodes=path.Nodes
local function portalEntity(text,fields)
    return setmetatable(fields or {},{__tostring=function() return text end})
end
local ladderEntity=portalEntity("Entity (01c0000100002bfa)",{Ladder={}})
path.Nodes={{Position={0,0,1},Portal=ladderEntity},{Position={0,3,1},Portal=ladderEntity},
    {Position={0,0,2},Portal="Entity (0000000000000000)"}}
check(h.path({0,0,0},{0,0,2},player).ladders==1,"a route counts each ladder it climbs once and ignores empty portals")
check(path.CanUsePortals==true,"out of a fight route queries go through passages like the game's move order")
player.CombatParticipant={CombatHandle={}}
h.path({0,0,0},{0,0,2},player)
check(path.CanUsePortals==false,"in a fight route queries keep passages out, even from a pooled request")
player.CombatParticipant=nil
-- A passage (live 2026-12-13, the wooden hatch: its node at the hatch, the next one on the far
-- side 1045 m off in the level's coordinates): no ladder, not walked, and the legs stop at it.
local hatch=portalEntity("Entity (01c0000100003c01)",{Uuid={EntityUuid="hatch-1"}})
path.Nodes={{Position={0,0,1}},{Position={0,0,2},Portal=hatch},{Position={500,0,500}},{Position={500,0,501}}}
local through=h.path({0,0,0},{500,0,501},player)
check(through.reached and through.ladders==0 and through.passages and through.passages[1].id=="hatch-1",
    "a route through a passage names the passage and counts no ladder")
check(math.abs(through.cost-3)<0.01,"the step through a passage is not counted as walked")
check(#through.nodes==2 and through.nodes[2][3]==2 and through.destination[1]==500,
    "a route's nodes stop at the passage and its destination is on the far side")
check(through.passages[1].landing[1]==500,"a passage keeps where the route comes out")
path.Nodes=flatNodes
-- A target on a rock above the ground (live 2026-11-30: heights 26.7 and 22.8 under a quest
-- character, no route to her): the guide goes to the ground under her that the game routes to.
do
    local realPath=h.path; local asked={}
    -- The game's own "close enough" ends the route on the ground within 6 m, in one search
    -- (2026-12-13; it replaced 25 searches of heights and rings).
    h.path=function(_,to,_,target,near)
        asked[#asked+1]={to=to,target=target,near=near}
        h.lastPath={durationMs=80}
        if (near or 0)>=6 and not target then return {reached=true,cost=9,destination={to[1],0,to[3]}} end
        return {reached=false}
    end
    local r=h.reach({0,0,0},{3,6,4},player,item,3)
    check(r and r.reached and r.approach and r.destination[2]==0 and r.destination[1]==3 and r.destination[3]==4
        and asked[1].target==item and #asked==2 and asked[2].near==6,
        "a target standing where nobody walks is reached at the ground near it, in one wide search")
    -- A wide search that searched and failed: the ground around is no closer, no rings.
    h.path=function() h.lastPath={durationMs=80}; return {reached=false} end
    local none=h.reach({0,0,0},{3,6,4},player)
    check(none and not none.reached and h.lastReach.tried==1,"a wide search that fails ends the fallback, the failed route is kept")
    -- A wide search that did not run (the target off the grid fails at once): heights and rings.
    h.path=function() h.lastPath={durationMs=0}; return {reached=false} end
    local off=h.reach({0,0,0},{3,6,4},player)
    check(off and not off.reached and h.lastReach.tried==26,"a target off the grid still tries the ground under and around it")
    h.path=function() return {reached=true,cost=2,destination={0,0,2}} end
    check(not h.reach({0,0,0},{0,0,2},player).approach,"a route to the target itself is not an approach")
    -- A far target the default search horizon cannot reach (GO Mods' measurement, the
    -- Blighted Village teahouse) is asked once more with the larger horizon.
    local horizons={}
    h.path=function(_,_,_,_,_,horizon)
        horizons[#horizons+1]=horizon or "default"
        if horizon then return {reached=true,cost=270,destination={0,0,2}} end
        return {reached=false,errorCause=1}
    end
    local far=h.reach({0,0,0},{0,0,2},player)
    check(far and far.reached and far.cost==270 and #horizons==2 and horizons[1]=="default" and horizons[2]==256000,
        "a route whose search ran out is asked again with the larger horizon")
    horizons={}
    h.path=function(_,_,_,_,_,horizon) horizons[#horizons+1]=horizon or "default"; return {reached=false,errorCause=3} end
    h.reach({0,0,0},{3,6,4},player)
    local onlyDefault=true; for _,v in ipairs(horizons) do if v~="default" then onlyDefault=false end end
    check(onlyDefault,"a route that failed for another cause is not asked again with the larger horizon")
    horizons={}
    h.path=function(_,_,_,_,_,horizon) horizons[#horizons+1]=horizon or "default"; return {reached=false,errorCause=1} end
    h.reach({0,0,0},{3,6,4},player)
    local ringsLong=#horizons>2; for i=2,#horizons do if horizons[i]~=256000 then ringsLong=false end end
    check(ringsLong,"after the larger horizon the ground around the target is searched with it too")
    h.path=realPath
end
-- A shut door on the only way (GO Mods' finding): the search is asked once more through doors
-- the character cannot open, and the first door the route crosses is said, by name and lock
-- once seen.
do
    path.CheckLockedDoors=nil
    h.path({0,0,0},{0,0,2},player,nil,nil,nil,true)
    check(path.CheckLockedDoors==false,"a door search lets the game's route through doors it cannot open")
    -- Out of a fight the route asks for the player's weighting (off dangerous surfaces), in one
    -- the plain route stays.
    local weighed=0
    path.UsePlayerWeighting=function(self) check(self==path,"the weighting is asked of the route's own request"); weighed=weighed+1 end
    check(h.path({0,0,0},{0,0,2},player).reached and weighed==1 and h.lastPath.weighted,"a calm route keeps off dangerous surfaces")
    local participant=player.CombatParticipant
    player.CombatParticipant={CombatHandle={}}
    h.path({0,0,0},{0,0,2},player)
    check(weighed==1,"a route in a fight is the game's plain one")
    player.CombatParticipant=participant
    path.UsePlayerWeighting=function() error("no weighting here") end
    check(h.path({0,0,0},{0,0,2},player).reached,"an extender without the weighting still routes")
    path.UsePlayerWeighting=nil
    local realPath,all=h.path,Ext.Entity.GetAllEntitiesWithComponent
    local gate={Uuid={EntityUuid="gate"},Transform={Transform={Translate={0.5,0,10}}}}
    local far={Uuid={EntityUuid="far door"},Transform={Transform={Translate={0,0,30}}}}
    Ext.Entity.GetAllEntitiesWithComponent=function(name)
        if name=="IsDoor" then return {far,gate} end
        return all and all(name) or {}
    end
    h.doorCells=nil; h.doorRoutes={}
    local calls={}
    h.path=function(_,_,_,_,_,horizon,doors)
        calls[#calls+1]={horizon=horizon,doors=doors}
        if not doors then return {reached=false,errorCause=3} end
        return {reached=true,cost=40,nodes={{0,0,5},{0,0,10},{0,0,20},{0,0,30},{0,0,40}},destination={0,0,40}}
    end
    local door=h.doorOnWay({0,0,0},{0,0,40},player)
    check(door and door.id=="gate" and math.abs(door.along-10)<0.01 and calls[1].doors,
        "the first door along the route is the one in the way, with how far along it stands")
    check(not door.name and not door.seen,"a door the party has not seen is not named")
    h.doorOnWay({0,0,0},{0,0,40},player)
    check(#calls==1,"the door answer is kept while the party stands")
    h.doorRoutes={}; h.visible.gate="visible"; h.states.gate={locked=true}
    door=h.doorOnWay({0,0,0},{0,0,40},player)
    check(door.name=="gate" and door.locked,"a door in sight is named, and said locked when it is")
    h.visible.gate=nil; h.states.gate=nil
    h.doorRoutes={}; calls={}
    h.path=function(_,_,_,_,_,horizon,doors)
        calls[#calls+1]={horizon=horizon,doors=doors}
        if horizon then return {reached=true,cost=40,nodes={{0,0,10}},destination={0,0,40}} end
        return {reached=false,errorCause=1}
    end
    check(h.doorOnWay({0,0,0},{0,0,40},player) and #calls==2 and calls[2].horizon==256000 and calls[2].doors,
        "a door search whose horizon ran out is asked with the larger one")
    h.doorRoutes={}
    h.path=function() return {reached=false,errorCause=3} end
    check(h.doorOnWay({0,0,0},{0,0,40},player)==nil,"with no way even through doors there is no door to say")
    h.path,Ext.Entity.GetAllEntitiesWithComponent=realPath,all
    h.doorCells=nil; h.doorRoutes={}
end
-- A jump across a gap (GO Mods' idea): a route can start from another point (the landing), and
-- the search takes the game's Jump stats and keeps its answer while the party stands.
do
    path.SourceAdjusted=nil
    h.path({0,0,0},{0,0,2},player,nil,1,nil,nil,{5,0,5})
    check(path.SourceAdjusted and path.SourceAdjusted[1]==5 and path.SourceOriginal[3]==5,"a route asked from the landing starts there")
    local realPath,stats=h.path,Ext.Stats
    Ext.Stats={Get=function(id) return id=="Projectile_Jump" and {TargetRadius=6.5,TargetCeiling=1.2} or nil end}
    local seen
    _G.WorldJumps={find=function(grid,nav,from,goal,o)
        seen={o=o,heights=grid.heights(0,0),blocked=grid.blocked(0,0,0)}
        nav.from({0,0,9},goal); nav.to({0,0,3})
        return {takeoff={0,0,3},landing={0,0,9},gap=6,tried=1},4
    end}
    local froms={}
    h.path=function(from,to,_,_,_,horizon,_,source) froms[#froms+1]={source=source,horizon=horizon}; return {reached=false,errorCause=1} end
    local jump=h.jumpToward({0,0,0},{0,0,30},player,3)
    check(jump and jump.gap==6 and seen.o.gapMax==8 and seen.o.up==1.2,"the reach and ceiling are the game's Jump's: "..tostring(seen.o.gapMax))
    check(froms[1].source and froms[1].source[3]==9 and froms[2].horizon==256000 and not froms[3].source,
        "the landing is asked from itself, with the larger horizon when the default runs out")
    local before=#froms
    check(h.jumpToward({0,0,0},{0,0,30},player,3)==jump and #froms==before,"the jump answer is kept while the party stands")
    h.path,Ext.Stats,_G.WorldJumps=realPath,stats,nil; h.jumpRoutes={}
end
-- A spoken route is kept while the party stands (2026-12-07: a quest target with no way
-- there searched 470 to 700 ms on every switch back to it); one with no way there stays so
-- within 10 m; the game's events and the layer acting drop them, and a kept answer the next
-- search contradicts is logged.
do
    local realReach=h.reach; local calls=0; local answer=true
    h.reach=function() calls=calls+1; return {reached=answer,cost=5} end
    h.forgetFacts(); h.routesFreshUntil=nil
    h.keptRoute("reach",{0,0,0},{50,0,0},player)
    h.keptRoute("reach",{0.5,0,0},{50,0,0},player)
    check(calls==1,"a route asked again from where the party stands is kept")
    h.keptRoute("reach",{3,0,0},{50,0,0},player)
    check(calls==2,"a route asked after a walk is searched again")
    answer=false; h.forgetFacts()
    h.keptRoute("reach",{3,0,0},{50,0,0},player); h.keptRoute("reach",{9,0,0},{50,0,0},player)
    check(calls==3,"no way there stays so while the party walks within 10 m")
    now=now+11000; answer=true
    h.keptRoute("reach",{3,0,0},{50,0,0},player)
    local note=h.diagnostics[#h.diagnostics]
    check(calls==4 and note.kind=="route-changed" and note.data.was==false and note.data.now==true,
        "a kept answer runs out, and one the next search contradicts is logged")
    h.act(actor,{1,0,0}); actions[#actions]=nil; table.remove(h.diagnostics)
    h.keptRoute("reach",{3,0,0},{50,0,0},player); h.keptRoute("reach",{3,0,0},{50,0,0},player)
    check(calls==6,"right after the layer acts, routes are searched every time")
    now=now-11000; h.reach=realReach; h.forgetFacts(); h.routesFreshUntil=nil
end
-- A death or a pickup drops that entity's facts and the routes to it, nothing else; an item
-- destroyed (an obstacle, a door broken down) can open a way and drops every route and verdict.
do
    local handlers={}
    Ext.Entity.OnCreate=function(name,fn) handlers[name]=fn; return name end
    Ext.Entity.OnDestroy=function() return "destroy" end
    local wh=Host.new()
    local calls=0
    wh.reach=function() calls=calls+1; return {reached=true,cost=5} end
    wh.keptRoute("reach",{0,0,0},{50,0,0},player)
    wh.keptRoute("reach",{0,0,0},{2,0,3},player,lootBody)
    wh.reachable={far={yes=true,due=math.huge}}; wh.facts.lootBody={}
    handlers.Death(lootBody)
    check(wh.facts.lootBody==nil and wh.reachable.far and calls==2,"a death keeps the openings' verdicts")
    wh.keptRoute("reach",{0,0,0},{50,0,0},player); wh.keptRoute("reach",{0,0,0},{2,0,3},player,lootBody)
    check(calls==3,"and the other routes, dropping only the route to the one who died: "..calls)
    handlers.InventoryMember(item)
    check(wh.reachable.far,"a pickup keeps them too")
    handlers.ItemDestroyed(item)
    wh.keptRoute("reach",{0,0,0},{50,0,0},player)
    check(not wh.reachable.far and calls==4,"an item destroyed drops every route and verdict")
    Ext.Entity.OnCreate,Ext.Entity.OnDestroy=nil,nil
end
-- The game's map markers (HUD data context, CurrentPlayer.WorldMap.Markers).
local function uiObject(values) return {GetAllProperties=function() return values end,GetProperty=function(_,key) return values[key] end} end
local function collection(list) return list end
local mapNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({
    WorldMap=uiObject({Markers={
        uiObject({Type="CharacterParty",Name="hparty",WorldPos={1,2},Height=0}),
        uiObject({Type="QuestMarker",Name="hhelm",WorldPos={0,2.7},Height=2.3,
            JournalItemView=uiObject({Quest=uiObject({Title="hquest"})})})}}),
    -- The journal as the HUD holds it: one section, two open quests, one finished objective.
    JournalItemContainers=collection({uiObject({QuestViews=collection({
        uiObject({QuestIsInProgress=true,Quest=uiObject({Title="hquest",IsMainQuest=true,Objectives=collection({
            uiObject({Description="hreach",IsCompleted=false,ObjectivePriority=1100}),
            uiObject({Description="hfind",IsCompleted=true,ObjectivePriority=1000})})})}),
        uiObject({QuestIsInProgress=true,Quest=uiObject({Title="hrescue",IsMainQuest=true,Objectives=collection({
            uiObject({Description="hfree",IsCompleted=false,ObjectivePriority=1000})})})}),
        uiObject({QuestIsInProgress=false,Quest=uiObject({Title="hdone",Objectives=collection({})})})})})})})})})
local quests=h.readQuestMarkers(mapNode)
check(#quests==1 and quests[1].name=="Localized hhelm" and quests[1].quest=="Localized hquest" and quests[1].title=="hquest"
    and quests[1].position[1]==0 and quests[1].position[2]==2.3 and quests[1].position[3]==2.7,
    "only quest markers are taken from the map, named in the game's words, WorldPos as x,z and Height as y")
check(h.readQuestMarkers(uiObject({}))==nil,"a widget without the map's markers gives no list")
local journal=h.readJournal(mapNode)
check(#journal==2 and journal[1].title=="hquest" and journal[1].main and journal[1].objectives[1].handle=="hfind"
    and journal[1].objectives[1].done and not journal[1].objectives[2].done,
    "the HUD's journal gives the open quests with their objectives, earliest first; finished quests are left out")
-- The people on the minimap, by entity (2026-12-08): a character marker with its GameObject's
-- EntityUUID joins the sight snapshot with the marker's side; a trader only within sight range;
-- what the server already sided keeps its side.
local peopleNode=uiObject({DataContext=uiObject({CurrentPlayer=uiObject({WorldMap=uiObject({Markers={
    uiObject({Type="CharacterNeutral",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000001"})}),
    uiObject({Type="CharacterEnemy",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000002"})}),
    uiObject({Type="Trader",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000003"})}),
    uiObject({Type="Trader",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000004"})}),
    uiObject({Type="CharacterParty",GameObject=uiObject({EntityUUID="aaaaaaaa-0000-0000-0000-000000000005"})}),
    uiObject({Type="CharacterNeutral"})}})})})})
local people=h.readMinimapPeople(peopleNode)
check(#people==5 and people[1].kind=="neutrals" and people[2].kind=="enemies" and people[3].trader and people[5].kind=="allies",
    "the minimap's people are read by entity with the marker's side, the party's own members as allies; markers without an entity are left out")
entity("aaaaaaaa-0000-0000-0000-000000000003",{3,0,0},{["ecl::Character"]=true})
entity("aaaaaaaa-0000-0000-0000-000000000004",{80,0,0},{["ecl::Character"]=true})
local realMarkers=h.questMarkers
h.questMarkers=function() end
h.questCache={at=h.time(),scene=h.scene,list={},people=people}
local merged={entities={["aaaaaaaa-0000-0000-0000-000000000001"]="allies"},sightRange=18.5}
h.addMinimapPeople(merged)
check(merged.entities["aaaaaaaa-0000-0000-0000-000000000001"]=="allies"
    and merged.entities["aaaaaaaa-0000-0000-0000-000000000002"]=="enemies",
    "minimap people join the sight snapshot, and what the server sided keeps its side")
check(merged.entities["aaaaaaaa-0000-0000-0000-000000000003"]=="neutrals" and not merged.entities["aaaaaaaa-0000-0000-0000-000000000004"],
    "a trader's marker counts only within sight range")
check(merged.entities["aaaaaaaa-0000-0000-0000-000000000005"]=="allies",
    "a party member no one of the party sees is still listed, as the minimap draws the party everywhere")
-- The minimap is read by the scan, not by each answer; a reading older than two seconds is not
-- used, so people the minimap no longer holds (a dialogue hides it) are not kept as seen.
h.questCache.at=h.time()-3
local stale={entities={},sightRange=18.5}
h.addMinimapPeople(stale)
check(next(stale.entities)==nil,"an old reading of the minimap adds no one")
-- A trader with no sight range in the answer counts within the last one known.
h.questCache.at=h.time(); h.sightRange=18.5
local noRange={entities={}}
h.addMinimapPeople(noRange)
check(noRange.entities["aaaaaaaa-0000-0000-0000-000000000003"]=="neutrals" and not noRange.entities["aaaaaaaa-0000-0000-0000-000000000004"],
    "a trader counts within the last known sight range when the answer has none")
h.sightRange=nil
-- The party on the controlled character's level, wherever it stands (U): not a companion in
-- camp, nor a dead one; a member at 0 is marked downed.
do
    local near=entity("partyNear",{5,0,0},{["ecl::Character"]=true}); near.Health={Hp=0}
    local far=entity("partyFar",{300,0,0},{["ecl::Character"]=true})
    local camp=entity("partyCamp",{1,0,0},{["ecl::Character"]=true}); camp.Level={LevelName="CAMP"}
    local dead=entity("partyDead",{2,0,0},{["ecl::Character"]=true}); dead.Death={}
    local query=Ext.Entity.GetAllEntitiesWithComponent
    Ext.Entity.GetAllEntitiesWithComponent=function(kind)
        if kind=="PartyMember" then return {player,near,far,camp,dead} end
        return query(kind)
    end
    local actorBefore=h.actor
    h.actor={entity=player,id="player",position={0,0,0}}
    local party=h.party() or {}
    local ids={}
    for _,m in ipairs(party) do ids[m.id]=m end
    check(ids.player and ids.partyNear and ids.partyFar and not ids.partyCamp and not ids.partyDead,
        "the party is every living member on this level, however far")
    check(ids.partyNear.downed and not ids.partyFar.downed and ids.partyFar.position[1]==300,"with its place, and a member at 0 marked downed")
    h.actor=actorBefore; Ext.Entity.GetAllEntitiesWithComponent=query
end
h.questMarkers=realMarkers
h.questCache={at=h.time(),scene=h.scene,list=quests,journal=journal}
_G.QuestData={oh={hreach="ESC_Reach",hfree="RES_Free"},obj={ESC_Reach={"ESC"},RES_Free={"RES"}},
    q={ESC={"hquest","MainQuest"},RES={"hrescue","MainQuest"}},cat={MainQuest={10}}}
local function questRows(options)
    local found={}
    for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.kind=="quests" then found[entry.id]=entry end end
    return found
end
local rows=questRows()
local escape,rescue=rows["questrow/hquest"],rows["questrow/hrescue"]
check(escape and escape.questRow and escape.name=="Localized hquest" and escape.objective=="Localized hreach"
    and escape.questId=="ESC" and escape.main and escape.rank==10,
    "one row per open quest, named and with its current objective in the game's words")
check(#escape.targets==1 and escape.targets[1].questMarker and escape.targets[1].near==3
    and escape.targets[1].name=="Localized hhelm" and escape.position[2]==2.3,
    "the map's own marker is the quest's target and the row stands where it is")
check(h.resolve(escape.targets[1].id,actor)==escape.targets[1],"a quest target resolves without sight of the point")
check(rescue and #rescue.targets==0 and rescue.position[1]==0,"a quest with no marker still has its row, at the party")
-- The quest helper: journal objective targets and the objects the story scripts name.
do
    local nav=_G.Nav
    local captive=entity("captive",{9,0,9},{["ecl::Character"]=true})
    local book=entity("book",{4,0,4},{["ecl::Item"]=true})
    _G.Nav=setmetatable({questMarks=function(t)
            if t.handle=="hreach" then return {{entity=item,pos={0,2.5,2.7},name="Helm",marker="HelmMk"}} end
            return {{entity=captive,pos={9,0,9},name="Captive",marker="CaptiveMk"}}
        end},{__index=nav})
    -- The quest's steps with the objective each belongs to: script targets count only for the
    -- objective open now (RES_Free); "later" moves a step of the next one (RES_Talk).
    local resSteps={RES={{"FindCaptive","hfc","RES_Free"},{"FoundRune","hfr","RES_Free"},{"ReadBook","hrb","RES_Free"},
        {"TakeBook","htb","RES_Free"},{"UsedRune","hur","RES_Talk"},{"Freed","hfd","RES_COMPLETION"}}}
    _G.QuestData.steps=resSteps
    _G.QuestTriggers={t={rune={{"RES","FoundRune","take"}},book={{"RES","ReadBook","read"}},other={{"OTHER","X","take"}},
        later={{"RES","UsedRune","use"}},guard={{"RES","FindCaptive","defeat"}},stranger={{"RES","FindCaptive","talk"}},
        lockbox={{"RES","FindCaptive","open"}}},
        byQuest={RES={"rune","book","later","guard","stranger","lockbox"},OTHER={"other"}}}
    -- A chest whose opening sets the flag the journal moves a step on (goal 3, 2026-11-30).
    local lockbox=entity("lockbox",{0,0,-12},{["ecl::Item"]=true})
    local guard=entity("guard",{0,0,12},{["ecl::Character"]=true})
    local stranger=entity("stranger",{12,0,0},{["ecl::Character"]=true})
    local later=entity("later",{3,0,3},{["ecl::Item"]=true})
    h.storyItems={level=h.level,list={{id="rune",name="hrune",holder="thrall",holderName="hthrall",body=true,position={20,0,20}},
        {id="loose",name="hloose",position={6,0,6}},{id="unseen",name="hunseen",position={6,0,7}},
        {id="chestrune",name="hchestrune",holder="chest2",holderName="hchest",position={6,0,8}}}}
    -- Seen by the party at some time: the thrall's body, the book, the loose item (no-spoilers
    -- rule, 2026-11-30: the helper names only what was seen).
    h.noteSeen({thrall="corpses",book="visible",loose="visible"})
    check(h.seen("thrall") and h.seenStore.file=="A11y/seen-hero.json" and h.seenStore.dirty,
        "what the party sees is remembered in one file per playthrough, named by the avatar")
    -- Another hero (a new game): another list, so the first game's names are not given.
    local keepStore=h.seenStore
    avatars={{Uuid={EntityUuid="otherhero"}}}; h.seenStore.scene=nil
    check(not h.seen("thrall") and h.seenStore.file=="A11y/seen-otherhero.json", "a new hero starts an empty seen list")
    avatars={{Uuid={EntityUuid="hero"}}}; h.seenStore=keepStore
    local guide=questRows({questHelp="guide"})
    check(h.storyWanted==true,"guide asks the server for the level's story items")
    local function ids(r) local s={} for _,t in ipairs(r.targets) do s[t.id]=t end return s end
    local e,r=ids(guide["questrow/hquest"]),ids(guide["questrow/hrescue"])
    check(not e["objective/HelmMk/item"],"an objective already under a map marker is not listed twice")
    check(r["objective/CaptiveMk/captive"] and r["objective/CaptiveMk/captive"].journal,
        "an objective's object without a map marker becomes a target of its quest")
    local rune=r["trigger/rune"]
    check(rune and not rune.storyTarget and rune.act=="search" and rune.body and rune.name=="Localized hthrall"
        and not rune.holder,"a story item on a seen body is that body to search, never the item's name")
    check(not r["trigger/guard"],"a step won by defeating someone is never a target: it tells of a fight to come")
    check(r["trigger/stranger"] and r["trigger/stranger"].act=="talk" and r["trigger/stranger"].name=="someone",
        "someone not met yet is a person to talk to, not a name")
    check(r["trigger/lockbox"] and r["trigger/lockbox"].act=="open" and r["trigger/lockbox"].name=="item",
        "an object the journal's flag rules name is a target to open, an unseen one called by what to do")
    check(r["trigger/book"] and r["trigger/book"].act=="read" and not r["trigger/book"].storyTarget,
        "an object the scripts name is a target too, with what the story wants done")
    -- Done with: a step heard from the story, a step in the journal, an item the party took.
    _G.Nav.stepsHeard={["RES/FoundRune"]=true}
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/rune"],
        "an object whose quest step the story already reached is no longer a target")
    _G.Nav.stepsHeard=nil
    -- The server's answer on reached steps, and the newest heard step naming the objective.
    _G.QuestData.obj.RES_Talk={"RES","htalk"}
    h.questSteps={["RES/FoundRune"]=true}
    local asked=questRows({questHelp="guide"})
    check(not ids(asked["questrow/hrescue"])["trigger/rune"],"a step the server says is reached ends its target")
    local ask; for _,a in ipairs(h.questAsk) do if a.id=="RES" then ask=a end end
    check(ask and #ask.steps==6 and ask.steps[5]=="UsedRune","the client asks the server about every step of an open quest")
    h.questSteps=nil
    _G.Nav.stepsHeard={["RES/FindCaptive"]=1,["RES/UsedRune"]=2}
    check(questRows({questHelp="guide"})["questrow/hrescue"].objective=="Localized htalk",
        "the newest step heard this session gives the row its objective, ahead of the HUD's journal copy")
    _G.Nav.stepsHeard=nil
    check(not ids(guide["questrow/hrescue"])["trigger/later"],"what moves a later objective of the quest is not offered")
    h.questSteps={["RES/Freed"]=true}
    check(not questRows({questHelp="guide"})["questrow/hrescue"],"a quest whose completing step is reached has no row")
    h.questSteps={["RES/#closed"]=true}
    check(not questRows({questHelp="guide"})["questrow/hrescue"],"nor one the story closed")
    h.questSteps=nil
    _G.QuestData.sh={hread={"RES","ReadBook"}}
    journal[2].objectives[1].steps={"hread"}
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/book"],
        "an object whose step is written in the journal is no longer a target")
    journal[2].objectives[1].steps=nil; _G.QuestData.sh=nil
    _G.QuestTriggers.t.book={{"RES","TakeBook","take"}}
    local tav=entity("tav",{0,0,0},{["ecl::Character"]=true}); tav.PartyMember={}
    book.InventoryMember={Inventory={InventoryIsOwned={Owner=tav}}}
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/book"],
        "an item the party carries is no longer a target to take")
    book.InventoryMember=nil; entities.tav=nil
    local loose=guide["questrow/story"]
    check(loose and loose.storyRow and #loose.targets==1 and loose.targets[1].id=="story/loose",
        "story items no open quest names have a row of their own, only the ones lying where they were seen")
    local seen=h.seenStore.rows; h.seenStore.rows={}
    local unseenBody=ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/rune"]
    check(unseenBody and unseenBody.name=="body","a body not seen yet is not named")
    h.seenStore.rows=seen
    local fogAt=h.fogAt; h.fogAt=function(p) return p[1]<15 end
    check(not ids(questRows({questHelp="guide"})["questrow/hrescue"])["trigger/rune"],"guide leaves out targets on unexplored ground")
    check(ids(questRows({questHelp="lead"})["questrow/hrescue"])["trigger/rune"],"the guide level lists them anywhere on the level")
    h.fogAt=fogAt
    local hints=questRows({questHelp="hints"})
    check(#hints["questrow/hrescue"].targets==0 and not hints["questrow/story"] and h.storyWanted==false,
        "hints keep the map's markers only and stop asking the server")
    h.setFollowed("RES",true)
    check(questRows()["questrow/hrescue"].followed and reports["A11y/quest-follow.json"],"a followed quest is marked and saved")
    h.setFollowed("RES",false)
    check(not questRows()["questrow/hrescue"].followed,"and can be unfollowed")
    check(not questRows({questHelp="lead",range=5})["questrow/story"],"loose story items stay within the scanner range")
    h.storyItems=nil; _G.Nav=nav; _G.QuestTriggers=nil; _G.QuestData.steps=nil; entities.captive=nil; entities.book=nil; entities.later=nil
    entities.guard=nil; entities.stranger=nil; entities.lockbox=nil
end
-- Goal 4 (2026-11-30): a quest whose target stands on another level. The journal's marker names
-- the level; a found shrine there is the way, else the nearest unexplored opening here, and
-- the area is named only once the party has been there.
do
    _G.QuestData.obj.RES_Free={"RES","hfree","FarMk"}
    _G.QuestData.mk={FarMk={{"SCL_Main_A","Item","far","hfar"}}}
    _G.PlaceData={wp={SCL_Main_A={{"wpScl","hwp","wpuuid",1,2,3}}},lvl={SCL_Main_A="hscl"}}
    _G.Nav.wpUnlocked={wpScl=true}; _G.Nav.wpName=function() return "Shrine" end
    local rescue=questRows({questHelp="guide"})["questrow/hrescue"]
    local travel=rescue and rescue.targets[1]
    check(travel and travel.travel and travel.name=="fast travel: Shrine" and rescue.otherArea==true and not travel.area,
        "a target on another level leads to a found shrine there; an area not visited is not named")
    h.noteLevel("SCL_Main_A")
    travel=questRows({questHelp="guide"})["questrow/hrescue"].targets[1]
    check(travel and travel.area=="Localized hscl","a visited area is named")
    _G.Nav.wpUnlocked={}
    local frontier=h.frontier
    h.frontier=function() return {{id="frontier/9",position={30,0,0},cells=1}} end
    local toward=questRows({questHelp="guide"})["questrow/hrescue"].targets[1]
    check(toward and toward.name=="passage toward the target" and toward.position[1]==30,
        "with no shrine found there, the nearest unexplored opening is the way toward the target")
    local hinted=questRows({questHelp="hints"})["questrow/hrescue"].targets[1]
    check(not (hinted and hinted.otherLevel), "the hints level does not lead off the level")
    h.frontier=frontier
    _G.QuestData.obj.RES_Free={"RES"}; _G.QuestData.mk=nil; _G.PlaceData=nil; _G.Nav.wpUnlocked=nil; _G.Nav.wpName=nil
end
-- Goal 5 (2026-11-30): a quest with no target at all says so, with something to do now.
do
    local frontier=h.frontier
    h.frontier=function() return {{id="frontier/7",position={0,0,20},cells=1}} end
    local rescue=questRows({questHelp="hints"})["questrow/hrescue"]
    check(rescue and rescue.noTarget=="map" and rescue.targets[1] and rescue.targets[1].explore
        and rescue.targets[1].name=="unexplored place" and rescue.targets[1].position[3]==20,
        "no target: the nearest unexplored place is offered to go to now")
    actor.combat=true
    rescue=questRows({questHelp="hints"})["questrow/hrescue"]
    check(rescue.noTarget=="combat" and #rescue.targets==0, "in a fight the row says to fight, and offers nothing to walk to")
    actor.combat=false
    h.frontier=function() return {} end
    rescue=questRows({questHelp="hints"})["questrow/hrescue"]
    check(rescue.noTarget=="explored" and #rescue.targets==0, "with nothing left unexplored the row says so")
    check(not questRows({questHelp="off"})["questrow/hrescue"].noTarget, "with the helper off nothing is added")
    h.frontier=frontier
end
_G.QuestData=nil
h.questCache=nil
-- Remembered objects: what was in sight stays listed, where it was last seen, once out of sight.
local options={rememberSeen=true,marks=true}
h.scan({0,0,0},10,actor,options)
local wasVisible=h.visible.chest; h.visible.chest=nil
local remembered
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then remembered=entry end end
check(remembered and remembered.remembered and remembered.marker and remembered.kind=="containers",
    "a container seen before is listed as remembered once out of sight")
check(h.resolve("chest",actor)==remembered,"a remembered object resolves for walking without sight")
local noMemory=true
for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do if entry.id=="chest" then noMemory=false end end
check(noMemory,"with the setting off nothing out of sight is remembered")
-- One the game takes out of the world is not listed (2026-12-08: the windmill's rope, taken off
-- stage once used, stayed "seen earlier"): the game holds it invisible. It is kept in memory: a
-- save from before puts it back, and it is "seen earlier" again.
do
    local chestEntity=entities.chest
    chestEntity.Invisibility={field_0=4}
    local row; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row==nil,"a remembered object the game holds invisible is not listed")
    chestEntity.Invisibility=nil
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row and row.remembered,"back in the world (an older save loaded), it is listed as seen earlier again")
    -- Picked up the same way: in an inventory it is not listed, and kept for a save from before.
    chestEntity.InventoryMember={Inventory={}}
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row==nil,"a remembered object someone picked up is not listed")
    chestEntity.InventoryMember=nil
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then row=entry end end
    check(row and row.remembered,"lying where it was again (an older save loaded), it is listed as seen earlier again")
end
-- The game's own target that the acting character does not see (another of the party does,
-- 2026-12-04: far enemies said by name alone): read from the creature, its side from the fight.
do
    local far=entity("far",{0,0,20},{["ecl::Character"]=true})
    _G.WorldUI={combatHost={relation=function(e) return e==far and "enemies" or "neutrals" end}}
    local row=h.targetItem(far)
    check(row and row.id=="far" and row.kind=="enemies" and row.position[3]==20,"a target outside sight is an enemy item: "..tostring(row and row.kind))
    _G.WorldUI=nil
    row=h.targetItem(far)
    check(row and row.kind=="neutrals","without the fight's side it is a stranger")
    check(h.targetItem(nil)==nil,"no entity, no item")
    entities.far=nil
end
-- A creature is only ever remembered as a body. One that lives again (a save loaded from before
-- the fight, 2026-12-05: five bandits remembered as bodies were listed with their live place and
-- health, "seen earlier", out of sight; the 2026-12-04 gallery bandits were the same) is a
-- memory of a time that is gone: forgotten, not listed from its live data.
do
    local bandit=entity("bandit",{0,0,5},{["ecl::Character"]=true})
    h.visible.bandit="corpses"
    h.scan({0,0,0},10,actor,options)
    h.visible.bandit=nil
    _G.WorldUI={combatHost={relation=function(e) return e==bandit and "enemies" or "neutrals" end}}
    local row; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="bandit" then row=entry end end
    check(row==nil,"a remembered body that lives again, out of sight, is not listed: "..tostring(row and row.kind))
    _G.WorldUI=nil
    row=nil; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="bandit" then row=entry end end
    check(row==nil,"and it stays forgotten")
    entities.bandit=nil
end
-- A body seen before is still a body once out of sight, and one searched and emptied stays
-- done with (live 2026-12-03: the looted fisher came back as an unsearched container).
do
    local nav=_G.Nav
    _G.Nav=setmetatable({lootOpened=function(e) return e.Loot and (e.Loot.Flags//2)%2==1 end,
        bodyContentsOf=function(e) return e.bodyItems or {} end},{__index=nav})
    lootBody.Loot={Flags=3}; lootBody.bodyItems={}
    h.scan({0,0,0},10,actor,options)
    local wasSeen=h.visible.lootBody; h.visible.lootBody=nil
    local body; for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="lootBody" then body=entry end end
    check(body and body.remembered and body.kind=="corpses" and body.contents=="empty",
        "a searched empty body out of sight stays an empty body, not an unsearched container")
    h.visible.lootBody=wasSeen; lootBody.Loot=nil; lootBody.bodyItems=nil; _G.Nav=nav
end
-- Doors and ways out are kept even with the setting off (2026-12-01: the door out of a cave).
h.scan({0,0,0},10,actor,{})
local doorVisible=h.visible.door; h.visible.door=nil
local keptDoor
for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do if entry.id=="door" then keptDoor=entry end end
check(keptDoor and keptDoor.remembered,"a door seen before stays listed with the setting off")
h.visible.door=doorVisible
-- A door that carried the party (a portal jump) is the way back, listed among the exits
-- wherever the cursor is; a portal whose door was never seen is not given away.
do
    local nav=_G.Nav
    _G.Nav=setmetatable({
        portalTables=function() return {{100,0,100,0,0,0,1,2},{1,0,0,100,0,100,2,1},{5,0,5,200,0,200,2,3}} end,
        regionOf=function(p) return p[1]<50 and 2 or 1 end,
        levelIndex=function() return {door={x=1,y=0,z=0},hatch={x=5,y=0,z=5}} end},{__index=nav})
    h.noteJump({100,0,101},{0,0,1})
    check(reports["A11y/way-back.json"],"the way back is saved")
    local back,hatch
    for _,entry in ipairs(h.scan({40,0,40},10,actor,{})) do
        if entry.id=="door" then back=entry end
        if entry.id=="hatch" then hatch=entry end
    end
    check(back and back.roomExit and back.leads=="the way you came in","the way back is an exit wherever the cursor is: "..tostring(back and back.leads))
    check(not hatch,"an unseen portal door is not listed")
    _G.Nav=nav
end
entities.chest=nil
local kept
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then kept=entry end end
check(kept and kept.remembered and kept.name=="chest","an object the client no longer holds is kept as last seen")
entities.chest=chest
chest._components["eoc::inventory::MemberComponent"]=true; chest.InventoryMember={Inventory="bag"}
h.forgetFacts("chest") -- the game's InventoryMember event
local gone=true
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.id=="chest" then gone=false end end
check(gone,"an object picked up is forgotten")
chest._components["eoc::inventory::MemberComponent"]=nil; chest.InventoryMember=nil; h.visible.chest=wasVisible
-- The player's own marks, per level, saved at once.
local mark=h.addMark({1,0,1},"chest")
check(mark.name=="Mark 1, chest" and reports["A11y/marks-A.json"],"a mark is numbered, named and saved for the level")
local markRow
for _,entry in ipairs(h.scan({0,0,0},10,actor,options)) do if entry.mark then markRow=entry end end
check(markRow and markRow.kind=="marks" and markRow.id==mark.id and h.resolve(mark.id,actor)==markRow,
    "a mark is listed and resolves for walking")
local hiddenMark=true
for _,entry in ipairs(h.scan({0,0,0},10,actor,{})) do if entry.mark then hiddenMark=false end end
check(hiddenMark,"with marks off no mark is listed")
check(h.removeMark(mark.id) and #h.marks()==0,"a mark can be removed")
path.DestinationReached=false
check(not h.path({0,0,0},{0,0,4},player,item).reached,"partial object approaches are rejected")
path.DestinationReached=true
-- Every record goes to the layer's log, channel world-nav, whole; the log writes a value JSON
-- cannot take as text (tests/log.lua), so nothing is cut here (2026-12-04: every "command"
-- record was lost in silence).
local logged={}
_G.Log={channel=function(name,options) return {record=function(kind,data) logged[#logged+1]={channel=name,console=options.console,kind=kind,data=data} end} end}
check(h.act(actor,{0,0,2},item,false) and #actions==1,"action uses native controller adapter")
local actionReport=h.diagnostics[#h.diagnostics]
check(actionReport.kind=="controller-action" and actionReport.data.accepted and actionReport.data.target=="item"
    and logged[#logged] and logged[#logged].channel=="world-nav" and logged[#logged].kind=="controller-action"
    and logged[#logged].data==actionReport.data and logged[#logged].console,
    "controller outcomes reach the log with the freshly resolved target, and the extender log")
h.diagnostic("command",{detail={action="next"},state={entity=print}})
check(logged[#logged].kind=="command" and logged[#logged].data.state.entity==print,"a record with an odd value reaches the log whole")
_G.Log=nil
item.ClientItem={Template={Description={Handle={Handle="description"}}}}
check(h.description({id="item"})=="Localized description","description uses game template localization")
check(h.place({0,0,0})=="Localized place","place adapter returns localized text, not the authored row")
fire=true; scan=h.scan({0,0,0},5,actor)
local hazard; for _,entry in ipairs(scan) do if entry.kind=="hazards" then hazard=entry end end
check(hazard and hazard.name=="Localized fire" and h.description(hazard)=="Localized burning","known hazardous surface uses game template text")
fire=false; check(not h.resolve(hazard.id,actor),"expired hazardous surface rechecked before action")
-- A route's hazard (WH40KRTAccess's path preview): one it ends in outranks one it crosses, and
-- the hazard the walker stands in is skipped until the route has left it.
do
    local hazardAt=h.hazardAt
    local burning
    h.hazardAt=function(p) return burning(p) end
    local nodes={{0,0,4},{0,0,10}}
    burning=function(p) return p[3]>=9 and "Fire" or p[3]>=3 and p[3]<=5 and "Acid" or nil end
    local r=h.hazardOnRoute(nodes,{0,0,0})
    check(r and r.ends and r.name=="Fire" and math.abs(r.at-10)<0.01,"a route ending in fire says so over the acid it crosses")
    burning=function(p) return p[3]>=3 and p[3]<=5 and "Acid" or nil end
    r=h.hazardOnRoute(nodes,{0,0,0})
    check(r and not r.ends and r.name=="Acid" and r.at>=3 and r.at<=4,"else the first hazard crossed, with how far on")
    burning=function(p) return p[3]<=2 and "Fire" or nil end
    check(h.hazardOnRoute(nodes,{0,0,0})==nil,"the fire the walker stands in is no news")
    burning=function(p) return (p[3]<=2 or p[3]>=6 and p[3]<=7) and "Fire" or nil end
    r=h.hazardOnRoute(nodes,{0,0,0})
    check(r and r.name=="Fire" and r.at>=6,"fire again after leaving it is said")
    h.hazardAt=hazardAt
end
h.cue("door",0.5,0,1); check(files[#files]:find("interactables/door.wav",1,true),"original category sound path loaded")
now=2400; h.context(); check(not h.resolve("item",actor),"expired sight does not expose old entities")
_G.Pad.editing=true; check(not h.context(),"text editing yields input"); _G.Pad.editing=false
check(h.context(),"persistent context-menu widget with no open popup does not block navigation")
popup.props.IsOpen=true; check(not h.context() and h.status().reason=="context menu open","actual open context-menu popup yields input")
popup.props.IsOpen=false; check(h.context(),"closing the popup restores world input while its container stays visible")
local unknown=node("ls.UIWidget",{Name="UnrelatedMenu",IsVisible=true})
canvas.children={table.unpack(hud)}; canvas.children[#canvas.children+1]=unknown
check(not h.context(),"unrecognized screen still blocks navigation behind the HUD")
unknown.props.IsVisible=false; check(h.context(),"hidden unsupported screen does not block the HUD")
-- The pad's party line: at rest (PartyLine_c) it is the HUD and the world stays; opened with LT
-- (PartyLineActive_c) it is a page the graph reads, and the world stands aside until it closes.
local restingLine=node("ls.UIWidget",{Name="PartyLine_c",IsVisible=true})
local activeLine=node("ls.UIWidget",{Name="PartyLineActive_c",IsVisible=true})
canvas.children={table.unpack(hud)}; canvas.children[#canvas.children+1]=restingLine
check(h.context() and _G.Pad.readerScope(_G.Pad.findWidgets())=="world","the resting party line is the world HUD")
canvas.children[#canvas.children+1]=activeLine
check(not h.context() and h.status().reason=="screen is not world HUD"
    and _G.Pad.readerScope(_G.Pad.findWidgets())~="world","the open party line stops the world and its reader")
table.remove(canvas.children)
check(h.context(),"closing the party line gives the world back")
canvas.children=hud
player.ClientCharacter.Flags="InDialog"; check(not h.context(),"dialog flag yields even with HUD widgets")
player.ClientCharacter.Flags="Active"
-- The opening film plays in PrepareRunning over a loaded level with the character and the HUD
-- widgets in it (logged live 2026-12-10).
local saidBefore,gameState=#spoken,"PrepareRunning"
Ext.Utils.GetGameState=function() return gameState end
check(not h.context() and h.status().reason=="game not running yet","no world before the game runs, its level and HUD up")
check(#spoken==saidBefore,"a moment in PrepareRunning is not called a film")
gameState="Running"; check(h.context(),"a level load that reaches Running gives the world at once")
gameState="PrepareRunning"; h.context(); h.gameStateAt=h.gameStateAt-2
check(not h.context() and #spoken==saidBefore+1 and spoken[#spoken]=="A film is playing; Escape skips it",
    "PrepareRunning held with only the HUD up is said once as a film, with the way out")
h.gameStateAt=h.gameStateAt-2; check(not h.context() and #spoken==saidBefore+1,"a film still playing is not said again")
canvas.children={table.unpack(hud)}; canvas.children[#canvas.children+1]=node("ls.UIWidget",{Name="LoadingScreen",IsVisible=true})
gameState="LoadLevel"; h.context(); gameState="PrepareRunning"; h.context(); h.gameStateAt=h.gameStateAt-2
check(not h.context() and #spoken==saidBefore+1,"PrepareRunning behind a loading screen is not a film")
canvas.children=hud
gameState="Running"; check(h.context(),"the world comes back when the game runs")
Ext.Utils.GetGameState=nil
player.ClientCharacter.Flags="Active"; keyboard=false; check(not h.context(),"controller and background mode yield input")
check(not h.padPublish,"no pad chords on an extender without PadInput")
-- With the extender's PadInput the world stays readable on the pad, without the keyboard.
local padOwned,padContext,padQueue,padSwitch=true,nil,{},nil
Ext.Graph={CanOwnPad=function() return padOwned end,SetPadContext=function(context) padContext=context; return true end,
    ResetPad=function() padContext=nil; padQueue={} end,PollPad=function() local e=table.remove(padQueue,1); if e then return table.unpack(e) end end,
    SetPadEnabled=function(on) padSwitch=on end}
local padHost=Host.new(); local padActor=padHost.context()
check(padActor and padActor.keyboard==false,"the pad reads the world and says the keyboard does not own it")
check(padHost.padPublish("pad/x",{33}) and padContext=="pad/x","pad context goes to the extender")
padQueue={{"pad/x",44}}; local polledContext,polledChord=padHost.padPoll()
check(polledContext=="pad/x" and polledChord==44,"pad chords come back from the extender")
padHost.padEnabled(false); padHost.padRelease(); check(padSwitch==false and padContext==nil,"off switch and release reach the extender")
padContext="graph/pad/x"; _G.GraphUI.speaks=function() return true end
check(not padHost.padPublish("pad/y",{33}) and padContext=="graph/pad/x","while a graph screen speaks the world does not publish on the pad")
padHost.padRelease(); check(padContext=="graph/pad/x","nor does it reset the graph's pad context")
_G.GraphUI.speaks=nil; padContext=nil
-- The plain HUD for the pad's bare buttons: the player from a HUD widget, no readied action, no radial.
local function vm(t) return setmetatable(t,{__index={GetProperty=function(self,name) return rawget(self,name) end}}) end
local minimap
for _,widget in ipairs(hud) do if widget.props.Name=="Minimap" then minimap=widget end end
check(padHost.context().plain==false and padHost.status().hud.reason=="player state unreadable","no player state: not plain")
local uiData=vm({AreRadialsOpen=false,ActiveState="Default"})
minimap.GetProperty=function(self,name) return self.props[name] end
minimap.props.DataContext=vm({CurrentPlayer=vm({UIData=uiData})})
check(padHost.context().plain==false and padHost.status().hud.reason=="no combat host","no combat host: not plain")
_G.WorldUI={combatHost=module("a11y-combat-host").new()}
check(padHost.context().plain==true,"the plain world HUD, read from the Minimap's player")
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Attack"})})
check(padHost.context().plain==true,"the game's hover preview (slot -1) is not a readied action")
-- The pad's radial readies the main-hand attack into slot -1 too (live 2026-12-04).
local combatHost=_G.WorldUI.combatHost
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Main Hand Attack",PrototypeID="Target_MainHandAttack"})})
combatHost.radialPointed("Target_MainHandAttack","Main Hand Attack")
check(padHost.context().plain==false and padHost.status().hud.armed=="Main Hand Attack","slot -1 holding what the radial pointed at is readied")
local hudPlayer=minimap.props.DataContext:GetProperty("CurrentPlayer")
now=now+5000; local kept=combatHost.armed(hudPlayer); now=now-5000
check(kept and kept.name=="Main Hand Attack","and stays readied while the game keeps it, long after the radial")
uiData.ActiveSlot=nil; check(padHost.context().plain==true,"gone once the game drops it")
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Main Hand Attack",PrototypeID="Target_MainHandAttack"})})
now=now+5000; local later=combatHost.armed(hudPlayer); now=now-5000
check(later==nil,"the same attack later in slot -1, with no radial pick, is the hover preview again")
combatHost.radialPointed("Target_RangedAttack","Ranged Attack")
check(padHost.context().plain==true,"a radial pick of another action does not ready the hovered attack")
uiData.ActiveSlot=nil; padHost.context()
-- Pointed at on the radial, then the radial shut with B: the game's hover preview a second later
-- on a creature is not the attack readied.
combatHost.radialPointed("Target_MainHandAttack","Main Hand Attack"); now=now+1000
uiData.ActiveSlot=vm({SlotIndex=-1,Content=vm({Name="Main Hand Attack",PrototypeID="Target_MainHandAttack"})})
local unpicked=combatHost.armed(hudPlayer); now=now-1000
check(unpicked==nil,"a radial closed without a choice readies nothing")
uiData.ActiveSlot=nil
uiData.ActiveSlot=vm({SlotIndex=2,Content=vm({Name="Fire Bolt",PrototypeID="Projectile_FireBolt"})})
local aiming=padHost.context()
check(aiming.plain==false and padHost.status().hud.reason=="action readied" and padHost.status().hud.armed=="Fire Bolt","a readied action: not plain")
-- The game's A with an action readied: counted once, and only when pressed while the world is read.
_G.Pad.confirmSerial=_G.Pad.confirmSerial or 0; padHost.context()
_G.Pad.confirmSerial=_G.Pad.confirmSerial+1
check(padHost.context().confirm==true,"an A with an action readied is the game's A")
check(padHost.context().confirm==nil,"and is taken once")
_G.Pad.editing=true; _G.Pad.confirmSerial=_G.Pad.confirmSerial+1; padHost.context(); _G.Pad.editing=nil
check(padHost.context().confirm==nil,"an A pressed while something else had the pad is not taken later")
-- The game's hover counts as the cycle's target only when the cycle holds it: an action just
-- readied rests the hover on the character itself, and that was said with "Target cannot be
-- self" before every Sneak Attack (2026-12-05).
do
    local ph={Inner={Inner={{Character=player}}},SelectableObjects={{field_0_Entity=upper}}}
    Ext.ClientUI.GetPickingHelper=function() return ph end
    local resting=padHost.context()
    check(resting.hovered==nil,"the hover resting on the character, outside the cycle, is no target")
    ph.Inner.Inner[1]={Character=upper}
    check(padHost.context().hovered==upper,"a hover the cycle holds is its target")
    ph.Inner.Inner[1]={Character=player}; ph.SelectableObjects={{field_0_Entity=player}}
    check(padHost.context().hovered==player,"the character itself, when the cycle holds it (Mage Armour), is too")
    Ext.ClientUI.GetPickingHelper=nil
end
uiData.ActiveSlot=nil; uiData.AreRadialsOpen=true
check(padHost.context().plain==false and padHost.status().hud.reason=="radial open","the radial open: not plain")
uiData.AreRadialsOpen=false; check(padHost.context().plain==true,"closing the radial makes it plain again")
minimap.props.DataContext=nil; minimap.GetProperty=nil; _G.WorldUI=nil
padOwned=false; check(not padHost.context(),"unfocused, or chords switched off: the world yields as before")
-- The game's camera on the pad: its yaw is the listener's, and its pan mode (left stick
-- click) puts the cursor at its look-at point. Read from the camera entity, never the picking helper.
local look,eye={0,0,10},{0,5,0}
local camera={GameCameraBehavior={TargetCurrent={0,0,9},PlayerInControl=true,CameraMode=0},
    Camera={Controller={WorldTransform={Translate=eye},LookAt=look}}}
local entitiesWith=Ext.Entity.GetAllEntitiesWithComponent
Ext.Entity.GetAllEntitiesWithComponent=function(kind) if kind=="GameCameraBehavior" then return {camera} end return entitiesWith(kind) end
local clockBefore=now
keyboard=false; padOwned=true; now=now+1000
local panned=padHost.context()
check(panned.aim and panned.aim[3]==10 and padHost.status().pan==true,"the look-at point far off the character is the pan cursor")
check(math.abs(panned.yaw)<0.001,"the listener faces where the camera looks: north")
local function lastPan() for i=#padHost.diagnostics,1,-1 do local row=padHost.diagnostics[i]; if row.kind=="pan-mode" then return row end end end
local logged=lastPan()
check(logged and logged.kind=="pan-mode" and logged.data.pan==true and type(logged.data.distance)=="number","the pan is logged with how far it went")
camera.Camera.Controller.LookAt={10,0,0}; now=now+50
check(padHost.context().aim[3]==10,"the camera is read at most five times a second")
now=now+300; local turned=padHost.context()
check(math.abs(turned.yaw-90)<0.001 and turned.aim[1]==10,"the yaw follows the camera turning east")
camera.Camera.Controller.LookAt={2,0,0}; now=now+300
check(padHost.context().aim,"a pan only ends close to the character (hysteresis)")
camera.Camera.Controller.LookAt={1,0,0}; now=now+300
local back=padHost.context()
check(back.aim==nil and padHost.status().pan==false and lastPan().data.pan==false,"back on the character ends the pan")
-- How the character stands, logged when it changes: the camera's select mode turning on shows.
local function movementRows() local rows={}; for _,row in ipairs(padHost.diagnostics) do if row.kind=="movement-state" then rows[#rows+1]=row end end; return rows end
now=now+1100; padHost.context()
local before=#movementRows()
check(before>=1 and movementRows()[before].data.running=="none","the pad's movement state is logged")
now=now+1100; padHost.context()
check(#movementRows()==before,"an unchanged state is not logged again")
camera.GameCameraBehavior.SelectMode=true; now=now+1100; padHost.context()
local rows=movementRows()
check(#rows==before+1 and rows[#rows].data.selectMode=="true","a change of the camera's select mode is logged")
-- North up: the active camera is held facing north with its turning stopped, and gets its
-- turning speeds back when the setting is turned off.
local b=camera.GameCameraBehavior
camera.Camera.Active,camera.Camera.AcceptsInput=true,true
b.RotationY,b.XRotationSpeed,b.XRotationSpeedMouse=10,3,2
padHost.keepNorth(true)
check(b.RotationY==45 and b.XRotationSpeed==0 and b.XRotationSpeedMouse==0,"north up holds the camera north and stops its turning")
b.RotationY=80; padHost.keepNorth(true)
check(b.RotationY==45,"and puts it back each frame it is turned")
padHost.keepNorth(false)
check(b.XRotationSpeed==3 and b.XRotationSpeedMouse==2,"turned off, the camera turns again at its own speeds")
b.RotationY=80; padHost.keepNorth(false)
check(b.RotationY==80,"and is left where the player turns it")
Ext.Entity.GetAllEntitiesWithComponent=entitiesWith; now=clockBefore
keyboard=true; check(padHost.context().keyboard==true and padHost.context().aim==nil,"the keyboard still owns when it is in use, with no camera read")
Ext.Graph=nil
keyboard=true; player.Level.LevelName="B"; h.context(); check(not h.surface({0,0,0}),"scene change forgets old terrain")
check(not h.accept(snapshot),"delayed reply cannot cross a scene even for the same actor")
check(h.status().audio.running==true,"native audio status is exposed for diagnosis")
local fallback=Host.new(); fallback.context()
local fresh=Server.snapshot(player,65536,1); fresh.tiles={}; fresh.terrainAvailable=false
check(not fallback.surface({0,0,0}),"physics fallback does not probe ground before a fresh sight reply")
check(fallback.accept(fresh),"fresh entity sight can authorize bounded physics terrain without ground viewshed")
local priorRays=rayCalls
check(fallback.surface({0,0,1}) and rayCalls>priorRays,"unobstructed nearby ground enables continuous cursor exploration")
local cached=rayCalls; check(fallback.surface({0,0,1}) and rayCalls==cached,"previously seen terrain does not repeat visibility rays")
rayBlocked=true; check(not fallback.surface({0,6,0}),"floor above the character is rejected when geometry occludes it")
check(fallback.lastSurface.reason=="visibility ray is occluded" and fallback.lastSurface.hit[2]==7,
    "terrain diagnostics preserve the blocking ray and full height")
rayTransparent=true; rayFloor=true
check(not fallback.surface({0,6,0}),"sight-through floor flags cannot expose the floor above through its ceiling")
rayFloor=false; rayOpaqueBehind=true
check(not fallback.surface({0,6,0}),"opaque geometry behind see-through scenery still blocks discovery")
rayOpaqueBehind=false
check(fallback.surface({0,0,4}),"scenery marked as sight-through does not create a false cursor boundary")
rayTransparent=false
rayBlocked=false; rayFail=true; check(not fallback.surface({0,6,0}),"failed physics query never reveals unknown ground")
rayFail=false; priorRays=rayCalls
check(not fallback.surface({100,0,100}) and rayCalls==priorRays,"ground outside actual sight range is rejected before tracing")
check(not fallback.wallTrace({0,0,0},{100,0,100}),"visibility range boundaries do not generate wall tones")
now=4000; check(not fallback.surface({0,6,0}),"stale sight cannot discover terrain through the physics fallback")
check(fallback.surface({0,0,1}),"previously seen ground remains explored after sight expires")
fallback.context(); fresh.sequence=2; check(fallback.accept(fresh),"next fresh sight reply restores ground discovery")
check(fallback.surface({0,6,0}),"a visible upper floor remains a separate known subgrid")
local originalSample=Ext.Navigation.SampleSurface
player.ClientCharacter.Template={MovementStepUpHeight=0.5}
fallback.context()
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and 0.48 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]==1,
    "continuous cursor accepts a step within the controlled character's game-owned step height")
-- The cursor climbs and drops what the character does by walking: its template's climbing
-- height, here 1.8 m; a 2 m ledge stops it.
player.ClientCharacter.Template={MovementStepUpHeight=0.5,IsWorldClimbingEnabled=true,WorldClimbingHeight=1.8}
fallback.context()
check(fallback.actor.climbHeight==1.8,"the climb height is the template's climbing height: "..tostring(fallback.actor.climbHeight))
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and 1.7 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]==1,"the cursor climbs a 1.7 m ledge the character climbs")
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and -1.7 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]==1,"and drops down one")
Ext.Navigation.SampleSurface=function(p) return {p[1],p[1]>0.25 and 2 or 0,p[3]},"3:0:0" end
check(fallback.trace({0,0,0},{1,0,0})[1]<0.5 and fallback.lastTrace.reason=="surface height discontinuity","a 2 m ledge stops the cursor")
player.ClientCharacter.Template={MovementStepUpHeight=0.5,IsWorldClimbingEnabled=false,WorldClimbingHeight=1.8}
fallback.context()
check(fallback.actor.climbHeight==0.5,"a character that does not climb goes no higher than its step")
-- The extender hands template values over as plain numbers; without a template the engine's
-- own defaults stand in: step 0.6, climbing 2.1 m.
player.ClientCharacter.Template=nil
fallback.context()
check(fallback.actor.stepHeight==0.6 and fallback.actor.climbHeight==2.1,
    "an unreadable template falls back to the engine's step and climbing height: "
    ..tostring(fallback.actor.stepHeight)..", "..tostring(fallback.actor.climbHeight))
player.ClientCharacter.Template={MovementStepUpHeight=0.5}
fallback.context()
Ext.Navigation.SampleSurface=function() return nil,"no navigation tile" end
Ext.Level.RaycastClosest=function() return nil end
check(not fallback.wallTrace({0,0,0},{1,0,0}),"missing navigation tiles without a physical obstacle do not sound as walls")
Ext.Level.RaycastClosest=function() return {Position={0.4,0.6,0},Normal={-1,0,0}} end
check(fallback.wallTrace({0,0,0},{1,0,0})[1]==0.4,"physical walls at the edge of grid coverage still produce wall distance")
Ext.Navigation.SampleSurface=originalSample
local hiddenReads=#reads; local fallbackScan=fallback.scan({0,0,0},5,fallback.actor)
local visibleItem=false; for _,entry in ipairs(fallbackScan) do if entry.id=="item" then visibleItem=true end end
check(visibleItem,"scanner and terrain fallback share the fresh visible-entity snapshot")
local queriedHidden=false; for i=hiddenReads+1,#reads do if reads[i]=="hidden" then queriedHidden=true end end
check(not queriedHidden,"terrain fallback does not broaden the entity scanner to hidden objects")
local Keys=module("a11y-world-keys")
local nav=module("a11y-world").new(h,Keys,module("a11y-world-audio"))
nav.tick()
local toggle=Keys.chord("A",3); local registered=false
for _,chord in ipairs(inputChords) do if chord==toggle then registered=true end end
check(nav.status().active and registered,"live HUD registers Ctrl+Shift+A with the native input broker")
inputQueue={{inputContext,toggle,false}}; nav.tick()
check(not nav.status().active and spoken[#spoken]=="Navigation focus off","registered Ctrl+Shift+A toggles navigation off and speaks")
nav.tick(); inputQueue={{inputContext,toggle,false}}; nav.tick()
check(nav.status().active and spoken[#spoken]=="Navigation focus on","Ctrl+Shift+A remains registered to restore navigation")
-- With the game's fog grid (one 4 m cell per side here), known ground is its explored layer:
-- explored ground needs no sight snapshot, fogged walkable ground is browsable but flagged.
do
    _G.WorldFrontier=module("a11y-world-frontier")
    local fogHost=module("a11y-world-host").new()
    local cells=string.char(255,0)  -- column 0 (x 0..4 m) explored, column 1 (x 4..8 m) fogged
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=16,MaxZ=8,Width=2,Height=1,Cells=cells} end
    local seen,fogged=fogHost.surface({1,0,1})
    check(seen and not fogged,"explored ground on the game map is known without a sight snapshot")
    seen,fogged=fogHost.surface({5,0,1})
    check(seen and fogged==true,"fogged walkable ground is browsable and reported as fog")
    check(fogHost.fogAt({5,0,1})==false and fogHost.fogAt({1,0,1})==true,"fog lookup follows the shroud cells")
    -- Whether the party reaches an opening is asked once and kept while new fog is cleared
    -- (2026-12-07: asking every opening again was 67 to 250 ms a time).
    local asked=0
    fogHost.reaches=function() asked=asked+1; return true end
    local walker={id="player",entity=player,position={1,0,1}}
    -- The search is background work: it starts in the scan and ends over the frames after it
    -- (advanceJobs); the scan meanwhile has the last finished search's openings, none at first.
    local function search(who)
        who=who or walker
        local before=fogHost.frontier({1,0,1},math.huge,who)
        for _=1,50 do if not fogHost.jobRunning("openings") then break end; fogHost.advanceJobs() end
        return fogHost.frontier({1,0,1},math.huge,who),before
    end
    local first,during=search()
    check(#during==0 and fogHost.jobRunning("openings")==nil,"the first search runs as background work, not in the scan's frame")
    cells=string.char(255,0,0,0); now=now+4000
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=16,MaxZ=16,Width=2,Height=2,Cells=cells} end
    local second,kept=search()
    check(#kept==#first,"while a search runs the scan keeps the last one's openings")
    check(#first>0 and #second>0 and asked==1 and fogHost.frontierCache.kept==1,
        "an opening's way is asked once and kept when the fog changes: "..#first..", "..asked)
    fogHost.forgetFacts(); cells=string.char(255,0,0,1); now=now+4000
    search()
    check(asked==2,"a scene change, jump, fight or game event asks again")
    -- Another character's search is its own: asked for it, and the first one's given back after.
    local mine=fogHost.frontierCache
    local companion={id="gale",entity=player,position={1,0,1}}
    local _,meanwhile=search(companion)
    check(#meanwhile>0 and #meanwhile==#fogHost.frontier({1,0,1},math.huge,walker) and fogHost.frontierBy.gale and fogHost.frontierBy.gale.actor=="gale",
        "a companion's openings are searched for it, the first character's shown meanwhile")
    fogHost.frontier({1,0,1},math.huge,companion)
    check(fogHost.frontierCache.actor=="gale" and not fogHost.frontierBorrowed,"and once its own are found, they are what is shown")
    check(fogHost.frontier({1,0,1},math.huge,walker) and fogHost.frontierCache==mine,"and the first character's come back")
    -- F1, F2, F1 before the second search ends: the first's search is given back, none started
    -- for it, and the second's runs on with its own verdicts to be kept for it.
    local wyll={id="wyll",entity=player,position={1,0,1}}
    local askedBefore,walkerVerdicts=asked,fogHost.reachable
    fogHost.reachable={} -- as h.context gives a character chosen anew its own verdicts
    local wyllVerdicts=fogHost.reachable
    fogHost.frontier({1,0,1},math.huge,wyll)
    check(fogHost.jobRunning("openings") and fogHost.jobRunning("openings").actor=="wyll","the third character's search starts")
    fogHost.reachable=walkerVerdicts
    fogHost.frontier({1,0,1},math.huge,walker)
    check(fogHost.frontierCache==mine and fogHost.jobRunning("openings") and fogHost.jobRunning("openings").actor=="wyll",
        "switching back mid-search gives the first its own and starts no search for it")
    for _=1,50 do if not fogHost.jobRunning("openings") then break end; fogHost.advanceJobs() end
    check(fogHost.frontierBy.wyll and fogHost.frontierBy.wyll.actor=="wyll" and fogHost.frontierCache==mine and asked==askedBefore+1,
        "the third's search ends in its own keeping, its route asked once")
    check(next(wyllVerdicts)~=nil and fogHost.reachable==walkerVerdicts,"its verdicts went to its own table")
    -- A dialogue's or a fight's end forgets the ways, not the characters' searches: the third's
    -- is still given back at once, and only its verdicts go.
    fogHost.forgetFacts()
    local afterTalk=fogHost.frontier({1,0,1},math.huge,wyll)
    check(#afterTalk>0 and fogHost.frontierCache.actor=="wyll" and next(fogHost.reachableBy)==nil,
        "after a dialogue a companion's kept search is shown at once, its verdicts forgotten")
    fogHost.frontier({1,0,1},math.huge,walker)
    -- A clear while the search runs ends it: the route asked before the clear is not written
    -- after it, and the search's result is dropped (a route here spends the frame's budget).
    local cache=fogHost.frontierCache
    asked=2 -- the count the steps below were written for
    fogHost.reaches=function() asked=asked+1; now=now+5; return true end
    fogHost.forgetFacts(); cells=string.char(255,1,0,1); now=now+4000
    fogHost.frontier({1,0,1},math.huge,walker); fogHost.advanceJobs()
    check(asked==3 and fogHost.jobRunning("openings") and next(fogHost.reachable)~=nil,"the route's verdict is written before the frame goes back")
    -- The next frame (the route's 5 ms ran over the 4 ms budget, paid back within a frame).
    fogHost.forgetFacts(); now=now+16; fogHost.advanceJobs()
    check(not fogHost.jobRunning("openings") and next(fogHost.reachable)==nil and fogHost.frontierCache==cache,
        "a clear meanwhile ends the search without its verdicts or its result")
    now=now-12021
    Ext.Navigation.GetShroud=nil; _G.WorldFrontier=nil
end
-- The change-only wall radar's game side: tile flags and the layer's hazard surfaces become
-- the radar's grid, and its walk asks the pathfinder from the walk's own point, with a horizon.
do
    _G.WorldRadar=module("a11y-world-radar")
    local radarHost=module("a11y-world-host").new(); radarHost.context()
    local heights,info=Ext.Level.GetHeightsAt,Ext.Level.GetTileDebugInfo
    Ext.Level.GetHeightsAt=function() return {0} end
    Ext.Level.GetTileDebugInfo=function(p)
        local wall=p[3]>1 and p[3]<1.5 and math.abs(p[1])<1
        return {MaxHeight=0,Flags=wall and {"WalkBlock"} or {},GroundSurface=p[1]<-1.5 and "Fire" or "None",CloudSurface="None"}
    end
    local events=radarHost.radar({0.25,0,0.25},0)
    local silent=#events>0; for _,e in ipairs(events) do if e.kind~="first" then silent=false end end
    check(silent,"the radar's first poll at the cursor is silent")
    local state=radarHost.radarState
    check(state.flags["0.25,1.25,0.0"].value.WalkBlock and state.radar.config.climbHeight==radarHost.actor.climbHeight,
        "tile flags and the character's climb height reach the radar")
    check(state.flags["-1.75,0.25,0.0"] and state.flags["-1.75,0.25,0.0"].value.Danger,"a hazardous surface is a radar hazard")
    check(path.SearchHorizon==500 and type(path.SourceOriginal)=="table" and #path.SourceOriginal==3,"walk routes start at the walk's point with a search horizon")
    check(radarHost.status().radar and radarHost.status().radar.routes>0,"status reports the radar's last poll")
    check(tostring(radarHost.status().radar.readings):find("north",1,true)~=nil,"the status describes the readings when it is read")
    local scene=radarHost.scene; radarHost.scene="another level"
    radarHost.radar({0.25,0,0.25},0)
    check(radarHost.radarState~=state and radarHost.radarState.scene=="another level","a new level starts a new radar")
    local fresh=radarHost.radarState; local id=radarHost.actor.id; radarHost.actor.id="another character"
    radarHost.radar({0.25,0,0.25},0)
    check(radarHost.radarState~=fresh,"another character starts a new radar")
    radarHost.actor.id,radarHost.scene=id,scene; state=radarHost.radarState
    radarHost.radarReset(); check(radarHost.radarState.radar.state[1]==nil,"a reset forgets every verdict")
    -- The fork's SampleTile, where there is one, answers instead of the debug read.
    local sampled,debugged=0,0
    Ext.Navigation.SampleTile=function(p)
        sampled=sampled+1
        local wall=p[3]>1 and p[3]<1.5 and math.abs(p[1])<1
        return {MaxHeight=0,Flags=wall and {"WalkBlock"} or {},GroundSurface="None",CloudSurface="None"}
    end
    Ext.Level.GetTileDebugInfo=function() debugged=debugged+1; return nil end
    local tiled=module("a11y-world-host").new(); tiled.context()
    tiled.radar({0.25,0,0.25},0)
    check(sampled>0 and debugged==0 and tiled.radarState.flags["0.25,1.25,0.0"].value.WalkBlock,
        "the radar reads its tiles through SampleTile when the extender has it")
    Ext.Navigation.SampleTile=nil
    -- The debug read writes into one shared record and leaves it unchanged on a miss: a miss
    -- must not hand the radar the tile of the column asked before.
    local shared={}
    Ext.Level.GetTileDebugInfo=function(p)
        if p[1]<1 then
            shared.SubgridId=1; shared.TileX=math.floor(p[1]*2); shared.TileY=math.floor(p[3]*2)
            shared.MaxHeight=0; shared.Flags=p[1]<0 and {"WalkBlock"} or {}
            shared.GroundSurface="None"; shared.CloudSurface="None"
        end
        return shared
    end
    local debugHost=module("a11y-world-host").new(); debugHost.context()
    debugHost.radar({0.25,0,0.25},0)
    local hits,stale=0,0
    for key,c in pairs(debugHost.radarState.flags) do
        local x=tonumber(key:match("^([^,]+)"))
        if x<1 and c.value then hits=hits+1 elseif x>=1 and c.value then stale=stale+1 end
    end
    check(hits>0 and stale==0,"a missed debug read is no tile, not the last column's: "..hits.." read, "..stale.." stale")
    Ext.Level.GetHeightsAt,Ext.Level.GetTileDebugInfo=heights,info; _G.WorldRadar=nil
end
-- Background work shares one budget a frame: jobs take turns starting a frame, a job hands the
-- frame back once the shared slice is spent, and a finished job reports its result.
do
    local wh=module("a11y-world-host").new()
    local micro=Ext.Utils.MicrosecTime
    local t=0
    Ext.Utils.MicrosecTime=function() return t end
    local log,done={},{}
    -- Each step costs 3 ms of the 4 ms budget.
    local function job(name,steps)
        return function()
            for i=1,steps do log[#log+1]=name..i; t=t+3000; wh.pace() end
            return name
        end
    end
    wh.startJob("a",job("a",3),function(result) done[#done+1]=result end)
    wh.startJob("b",job("b",2),function(result) done[#done+1]=result end)
    local function frame() t=t+16000; wh.advanceJobs() end
    wh.advanceJobs()
    check(table.concat(log,",")=="a1,a2","the first frame's slice goes to the first job until spent: "..table.concat(log,","))
    frame()
    check(table.concat(log,",")=="a1,a2,b1,b2","the next frame begins with the other job: "..table.concat(log,","))
    frame()
    check(table.concat(done,",")=="a,b" and #wh.jobs==0,"both finish and report: "..table.concat(done,","))
    -- A step that runs far over (a route of 30 ms) is paid back: the work rests for the frames
    -- the overrun would fill at 4 ms each, so it averages the budget (2026-12-13).
    local function slow(name)
        return function() for i=1,3 do log[#log+1]=name..i; t=t+30000; wh.pace() end end
    end
    wh.startJob("s",slow("s"))
    frame()
    local steps=#log
    for _=1,5 do frame() end
    check(#log==steps,"after a 30 ms step the work rests the next frames: "..table.concat(log,","))
    for _=1,3 do frame() end
    check(#log==steps+1,"and goes on once the overrun is paid back: "..table.concat(log,","))
    -- One call held for 900 ms rests the work half a second at most, and an empty list no rest.
    wh.jobs={}; wh.workRestUntil=nil
    wh.startJob("z",function() t=t+900000; wh.pace(); log[#log+1]="z2" end)
    frame()
    check(wh.workRestUntil and wh.workRestUntil-t/1000<=500,"a call held 900 ms rests the work 500 ms at most")
    wh.jobs={}; frame()
    check(wh.workRestUntil==nil,"with nothing to do there is no rest to wait out")
    wh.startJob("a",job("x",5)); wh.startJob("a",job("y",1)); frame()
    check(#wh.jobs==0 and log[#log]=="y1","a job started again by name replaces the old one")
    Ext.Utils.MicrosecTime=micro
end
-- An interaction is asked of the game first and followed after (2026-12-10: four objects said
-- "Interacting with" while the character never moved): the game's refusal is said and nothing
-- installed; an object out of reach is watched, and standing still past the watch says the
-- game's reason or that nothing happened; moving ends it unsaid; an object within reach is not
-- followed.
do
    local ih=module("a11y-world-host").new()
    local onNext,ticks=Ext.OnNextTick,{}
    Ext.OnNextTick=function(fn) ticks[#ticks+1]=fn end
    local function frames() for _=1,30 do local q=ticks; ticks={}; if #q==0 then break end; now=now+50; for _,fn in ipairs(q) do fn() end end end
    _G.WorldUI=_G.WorldUI or {}
    local realCombat=_G.WorldUI.combatHost
    local preview,hovered={canExecute=false,info={"Target point is unreachable"}},nil
    _G.WorldUI.combatHost={hover=function(e) hovered=e end,preview=function() return preview end,padMode=function() return false end}
    local acted,said,result=0,nil,nil
    ih.act=function() acted=acted+1; return true end
    ih.speak=function(text) said=text end
    local me={id="me",position={0,0,0}}
    ih.actor=me
    -- Only a preview of the object's own task refuses: the default attack's "no" is not the
    -- interaction's.
    local previewTask={TaskType="ItemUse"}
    local using={id="me",position={0,0,0},entity={ClientCharacter={InputController={PreviewTask=previewTask}}}}
    ih.actChecked(using,{6,0,0},"COCOON",function(ok,why) result={ok,why} end); frames()
    check(hovered=="COCOON" and acted==0 and result[1]==false and result[2]=="Target point is unreachable",
        "the game's refusal is said and nothing is installed")
    previewTask.TaskType="DefaultTargetAction"
    ih.actChecked(using,{1,0,0},"CHEST",function(ok,why) result={ok,why} end); frames()
    check(acted==1 and result[1]==true,"the attack's refusal does not stop the interaction")
    acted=0
    preview={canExecute=true,info={}}
    ih.actChecked(me,{6,0,0},"COCOON",function(ok) result={ok} end); frames()
    check(acted==1 and result[1]==true and ih.actWatch~=nil,"an object out of reach is installed and followed")
    ih.followAct(false,false)
    check(ih.actWatch~=nil and said==nil,"within the watch nothing is said")
    now=now+1600; ih.followAct(false,false); frames()
    check(said=="Nothing happened" and ih.actWatch==nil,"standing still past the watch says so: "..tostring(said))
    ih.actChecked(me,{6,0,0},"COCOON",function() end); frames()
    preview={canExecute=false,info={"Path is interrupted!"}}
    said=nil; now=now+1600; ih.followAct(false,false); frames()
    check(said=="Path is interrupted!","with the game's reason when it gives one: "..tostring(said))
    preview={canExecute=true,info={}}
    ih.actChecked(me,{6,0,0},"COCOON",function() end); frames()
    said=nil; ih.actor={id="me",position={1,0,0}}; ih.followAct(false,false)
    check(ih.actWatch==nil and said==nil,"moving ends the watch unsaid")
    ih.actor=me; ih.actChecked(me,{6,0,0},"COCOON",function() end); frames()
    said=nil; ih.followAct(true,false)
    check(ih.actWatch==nil and said==nil,"a screen opening ends the watch unsaid")
    ih.actChecked(me,{1,0,0},"LEVER",function() end); frames()
    check(ih.actWatch==nil,"an object within reach is not followed")
    -- With no reason from the game, its pathfinder names the cause (a cocoon 2.5 m up, 2026-12-10).
    local upMe={id="me",position={0,0,0},entity="ME"}
    ih.actor=upMe; preview={canExecute=true,info={}}
    local way=false
    ih.reaches=function() return way end
    ih.actChecked(upMe,{6,2.5,0},"COCOON",function() end); frames()
    said=nil; now=now+1600; ih.followAct(false,false); frames()
    check(said=="No way there, 2.5 m higher","no route says so, with the height: "..tostring(said))
    way=true
    ih.actChecked(upMe,{6,2.5,0},"COCOON",function() end); frames()
    said=nil; now=now+1600; ih.followAct(false,false); frames()
    check(said=="Nothing happened","with a route and no reason, that nothing happened: "..tostring(said))
    _G.WorldUI.combatHost=realCombat; Ext.OnNextTick=onNext
end
-- The room map is one layer, sampled at the height it was built at: a character who climbs and
-- drops between two heights it holds starts no build (2026-12-08, a fight on the spider ledges
-- rebuilt on every climb); another floor under the feet waits for the map to be 5 s old, and a
-- character beyond the layer rebuilds at once.
do
    _G.WorldRooms=module("a11y-world-rooms")
    local rh=module("a11y-world-host").new()
    local cells=string.char(0)
    Ext.Navigation.GetShroud=function() return {Scale=0.125,MinX=0,MinZ=0,MaxX=8,MaxZ=8,Width=1,Height=1,Cells=cells} end
    rh.scene="A/player"
    local function built(height,floor,age)
        local map={level="A",cells=cells,at=rh.time()-age,refY=0,w=2,d=1,x0=-0.25,z0=-0.25,cell=0.5,
            y={[0]=floor,[1]=floor},res={label={[0]=0,[1]=0}},rooms={},count=0}
        rh.roomMap=map; rh.roomJob=nil; rh.actor={position={0,height,0}}; rh.shroudCache=nil
        rh.advanceRooms()
        return rh.roomMap~=map or rh.roomJob~=nil
    end
    check(not built(5,5,0),"a new map that sampled the ledge under the feet is kept")
    check(not built(5,5,6) and not built(0,0,6),"climbing and dropping between floors the map holds builds nothing")
    check(not built(5,0,1),"another floor under the feet waits for the map to be 5 s old")
    check(built(5,0,6),"another floor under the feet rebuilds once the map is 5 s old")
    check(built(9,9,0),"a character beyond the map's layer rebuilds at once")
    -- The next party member's turn in a fight changes the scene, not the level.
    rh.scene="A/wyll"
    check(not built(0,0,6),"another character of the party on the same level keeps the map")
    rh.scene="B/wyll"
    check(built(0,0,0),"another level builds its own")
    Ext.Navigation.GetShroud=nil; _G.WorldRooms=nil
end
-- The fog grid is read again only once the character has moved, and every 10 s whatever
-- happens: on WLD_Main_A each read cost 70 to 80 ms (2026-12-08).
do
    local sh=module("a11y-world-host").new()
    local reads=0
    Ext.Navigation.GetShroud=function() reads=reads+1; return {Scale=0.125,MinX=0,MinZ=0,MaxX=8,MaxZ=8,Width=1,Height=1,Cells="x"} end
    sh.scene="A/player"; sh.actor={position={0,0,0}}
    local start=now
    sh.shroud(); now=start+1500; sh.shroud(); now=start+5000; sh.shroud()
    check(reads==1,"a character standing still reads the fog grid once in 5 s, read "..reads)
    sh.actor.position={3,0,0}; now=start+5500; sh.shroud()
    check(reads==2,"a character who moved has it read again")
    sh.actor.position={6,0,0}; now=start+6500; sh.shroud()
    check(reads==2,"no sooner than 2 s after the last read")
    now=start+15600; sh.shroud()
    check(reads==3,"and every 10 s whatever happens")
    now=start; Ext.Navigation.GetShroud=nil
end
do
    -- The ground's material comes from the fork's SampleTile; a footstep loads our bank once and
    -- posts the material's event from it on the character's sound object, Stone where it has none.
    local footHost=module("a11y-world-host").new()
    local sample,audio=Ext.Navigation.SampleTile,Ext.Audio; local calls,loads={},0
    Ext.Navigation.SampleTile=function(p) return p[1]>0 and {Material="Stone"} or {Material="Unassigned"} end
    Ext.Audio={LoadBank=function(b) loads=loads+1; calls[#calls+1]="load:"..b; return true end,
        PostEvent=function(o,e) calls[#calls+1]=tostring(o)..":"..e; return e~="BG3A_Footstep_Book_Medium" end}
    check(footHost.groundMaterial({1,0,0})=="Stone" and footHost.groundMaterial({-1,0,0})==nil,"the tile's material, none when unassigned")
    footHost.actor={entity="hero"}
    check(footHost.footstep("Grass","Quiet") and calls[1]=="load:BG3ACCESS_FOOTSTEPS" and calls[2]=="hero:BG3A_Footstep_Grass_Quiet",
        "a footstep loads our bank and posts the material's event on the character's sound object: "..table.concat(calls,", "))
    check(footHost.footstep("Book","Medium") and calls[#calls]=="hero:BG3A_Footstep_Stone_Medium" and loads==1,
        "a material with no step of its own steps as stone, and the bank is loaded once")
    Ext.Navigation.SampleTile=nil
    check(footHost.groundMaterial({1,0,0})==nil,"no material on an extender without SampleTile")
    Ext.Navigation.SampleTile,Ext.Audio=sample,audio
end
-- Unexplored places (the player's idea, 2026-12-12): the level's named places the party has
-- not stood in nor seen on the map, nameless unless asked, one row for a place and the places
-- inside it, and a place on another island led to through its door, never dropped.
do
    local places,nav=_G.PlaceData,_G.Nav
    _G.PlaceData={sub={TST_A={
        {"BIG","hbig",50,0,50,-5,20,{0,0,100,0,100,100,0,100}},
        {"POND","hpond",50,0,50,-5,20,{40,40,60,40,60,60,40,60}},
        {"CAVE","hcave",500,0,500,-5,20,{480,480,520,480,520,520,480,520}},
        {"HOME","hhome",-50,0,-50,-5,20,{-60,-60,-40,-60,-40,-40,-60,-40}}}}}
    local ph=module("a11y-world-host").new()
    ph.scene="TST_A/hero"; ph.markers={}
    local function rows(options,at)
        local out={}; ph.unexploredPlaces(out,{position=at or {-50,0,-50}},options or {})
        local by={}; for _,item in ipairs(out) do by[item.id:match("[^/]+$")]=item end
        return by,out
    end
    local by,out=rows()
    check(by.BIG and by.CAVE and not by.POND and not by.HOME and #out==2,
        "the places not stood in are listed, a place inside an unexplored one is left to it")
    check(by.BIG.name=="Unexplored place" and by.BIG.kind=="places" and by.BIG.placeRow and by.BIG.marker,
        "a place has no name by default: "..tostring(by.BIG.name))
    check(by.BIG.position[1]>40 and by.BIG.position[1]<60 and by.BIG.position[3]>40 and by.BIG.position[3]<60,
        "a place is walked to at its middle")
    check(ph.resolve(by.BIG.id,{context=ph.scene})==by.BIG,"a place resolves without sight or ground under it, so I walks there")
    by=rows({placeNames=true})
    check(by.BIG.name=="Localized hbig, unexplored place","with the setting on a place says the game's name: "..tostring(by.BIG.name))
    by=rows(nil,{10,0,10})
    check(not by.BIG and by.POND,"a place stood in is explored, and the place inside it comes up")
    check(ph.seenStore.places["TST_A/BIG"] and ph.seenStore.places["TST_A/HOME"],"the places stood in are kept with the playthrough")
    -- Another island: the row stands at the first door on the way, said by what stands there
    -- once the party has seen it.
    local routed=true
    _G.Nav=setmetatable({
        regionOf=function(p) return p[1]>400 and 2 or 1 end,
        portalTables=function() return {{30,0,30,490,0,490,1,2}} end,
        routeTo=function(goal,from,opts) check(opts and opts.uncapped,"a place's door is asked for without the length cap")
            return routed and {first={30,0,30,490,0,490,1,2},firstIndex=1} or nil end,
        levelIndex=function() return {hatch={x=30,y=0,z=30,kind="hatch"}} end},{__index=nav})
    by=rows(nil,{10,0,10})
    check(by.CAVE and by.CAVE.entrance and by.CAVE.position[1]==30 and by.CAVE.leads=="entrance",
        "a place on another island is led to its door: "..tostring(by.CAVE and by.CAVE.leads))
    ph.seenStore.rows.hatch=true
    by=rows(nil,{10,0,10})
    check(by.CAVE.leads=="entrance: hatch","a door the party has seen is named by what it is: "..tostring(by.CAVE.leads))
    ph.placeVia={}; routed=false
    by=rows(nil,{10,0,10})
    check(by.CAVE and not by.CAVE.entrance and by.CAVE.leads=="no known way in",
        "with no door known the place is still listed, and says so")
    -- Explored on the game's map counts only on an island the party has stood on.
    ph.seenStore.places={}; ph.fogAt=function() return true end
    for _,g in ipairs(ph.placeGroupsOf("TST_A")) do g.fog=nil end
    by=rows(nil,{-50,0,-50})
    check(not by.BIG and not by.POND and by.CAVE,"a place explored on the map is not listed, unless it lies on an island never stood on")
    _G.PlaceData,_G.Nav=places,nav
end
-- Nameless places behind the same door are one row with their count (live 2026-12-17: thirty
-- identical rows); named, each keeps its own row.
do
    local places,nav=_G.PlaceData,_G.Nav
    _G.PlaceData={sub={TST_C={
        {"HALL","hhall",500,0,500,-5,20,{480,480,520,480,520,520,480,520}},
        {"VAULT","hvault",600,0,600,-5,20,{580,580,620,580,620,620,580,620}},
        {"YARD","hyard",50,0,50,-5,20,{0,0,100,0,100,100,0,100}}}}}
    _G.Nav=setmetatable({regionOf=function(p) return p[1]>400 and 2 or 1 end,
        portalTables=function() return {{30,0,30,490,0,490,1,2}} end,
        routeTo=function() return {first={30,0,30,490,0,490,1,2},firstIndex=1} end,
        levelIndex=function() return {} end},{__index=nav})
    local ph=module("a11y-world-host").new()
    ph.scene="TST_C/hero"; ph.markers={}; ph.fogAt=function() return nil end
    local out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    local door,yard
    for _,item in ipairs(out) do if item.entrance then door=item elseif item.id:find("YARD") then yard=item end end
    check(#out==2 and door and yard and door.name=="2 unexplored places" and door.leads=="entrance",
        "two nameless places behind one door are one row: "..tostring(door and door.name).." of "..#out)
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{placeNames=true})
    check(#out==3,"named, each place behind the door keeps its row: "..#out)
    _G.PlaceData,_G.Nav=places,nav
end
-- A place's point is the floor nearest the place's own height, inside it; a place in a cave
-- (another island, live 2026-12-12: the owlbear's nest) is then led to through its entrance,
-- not "arrived at" on the ground outside.
do
    local places,nav=_G.PlaceData,_G.Nav
    _G.PlaceData={sub={TST_B={{"CAMP","hcamp",50,0,50,-5,20,{0,0,100,0,100,100,0,100}}}}}
    _G.Nav=setmetatable({regionOf=function(p) return p[2]<-1 and 2 or 1 end,
        portalTables=function() return {{30,0,30,50,-3,50,1,2}} end,
        routeTo=function() return {first={30,0,30,50,-3,50,1,2},firstIndex=1} end,
        levelIndex=function() return {} end},{__index=nav})
    local ph=module("a11y-world-host").new()
    ph.scene="TST_B/hero"; ph.markers={}; ph.fogAt=function() return nil end
    ph.heights=function() return {-3,6} end
    ph.surface=function(p) return {p[1],p[2],p[3]} end
    local out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    check(out[1] and out[1].entrance and out[1].position[1]==30 and out[1].leads=="entrance",
        "a place whose own floor is on another island is led to its entrance: "..tostring(out[1] and out[1].leads))
    out={}; ph.unexploredPlaces(out,{position={-50,-10,-50}},{})
    check(out[1] and not out[1].entrance and out[1].position[2]==-3,"from inside, its own floor: "..tostring(out[1] and out[1].position[2]))
    -- A floor above the place's heights is another place: the plain ground at its probe instead.
    ph.heights=function() return {40} end
    for _,g in ipairs(ph.placeGroupsOf("TST_B")) do g.target,g.targetRegion=nil,nil end
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    check(out[1] and out[1].position[2]==0,"a floor outside the place's heights is never its point: "..tostring(out[1] and out[1].position[2]))
    -- Getting there counts it as stood in.
    check(ph.placeVisited(out[1].id),"a place walked to is marked")
    out={}; ph.unexploredPlaces(out,{position={-50,0,-50}},{})
    check(#out==0,"and is no longer listed")
    _G.PlaceData,_G.Nav=places,nav
end
-- F1-F4 to a companion far off is no door that carried the party: no way back is written and
-- the level's maps stay; whether an opening is reached is each character's own, given back when
-- it is chosen again; the same character carried 40 m is a jump (2026-12-13).
do
    local me,note=_G.Nav.me,h.noteJump
    local jumps=0
    h.noteJump=function() jumps=jumps+1 end
    local far=entity("far",{40,0,0},{["ecl::Character"]=true}); far.Level={LevelName=player.Level.LevelName}
    h.requestedAt=-math.huge; h.context()
    h.reachable={kept={yes=true,due=math.huge}}
    local doors={}
    h.doorsScene,h.doorCells=h.level,doors
    _G.Nav.me=function() return far end
    h.requestedAt=-math.huge; h.context()
    check(jumps==0 and not h.reachable.kept and h.levelDoors()==doors and h.scene:find("/far",1,true),
        "switching to a companion 40 m off is no jump, keeps the level's maps, and has its own verdicts")
    h.reachable.mine={yes=false,due=math.huge}
    _G.Nav.me=me
    h.requestedAt=-math.huge; h.context()
    check(h.reachable.kept and not h.reachable.mine,"the first character's verdicts come back with it")
    _G.Nav.me=function() return far end
    h.requestedAt=-math.huge; h.context()
    check(h.reachable.mine,"and the companion's with the companion")
    far.Transform.Transform.Translate={80,0,0}
    h.requestedAt=-math.huge; h.context()
    check(jumps==1 and not h.reachable.mine,"the same character carried 40 m is one")
    -- A level change drops every character's kept search, the selected one having none yet.
    h.frontierCache=nil; h.frontierBy={kept={scene=h.level}}; h.frontierBorrowed={scene=h.level}
    local levelName=far.Level.LevelName
    far.Level={LevelName="Elsewhere"}
    h.requestedAt=-math.huge; h.context()
    check(next(h.frontierBy)==nil and h.frontierBorrowed==nil,"leaving the level drops the searches kept for it")
    far.Level={LevelName=levelName}
    _G.Nav.me,h.noteJump=me,note
    h.requestedAt=-math.huge; h.context()
    entities.far=nil
end
-- A passage's own conditions (live 2026-12-13): the stony crevice lets only small or tiny
-- characters through, the burrow only tiny ones; a hatch has none; InteractionDisabled is no use.
do
    local get=Ext.StaticData.Get
    Ext.StaticData.Get=function(guid) return {Name=guid} end
    local small="Tagged('WEIGHT_SMALL', context.Source) or Tagged('WEIGHT_TINY', context.Source)"
    entities.crevice={UseAction={UseActions={{Type="Teleport",Conditions=small},{Type="Unknown35",Conditions=""}}}}
    entities.burrow={UseAction={UseActions={{Type="Teleport",Conditions="Tagged('WEIGHT_TINY', context.Source)"}}}}
    entities.plainHatch={UseAction={UseActions={{Type="Teleport",Conditions=""}}}}
    entities.disabledHatch={InteractionDisabled={},UseAction={UseActions={{Type="Teleport",Conditions=""}}}}
    entities.oddCrevice={UseAction={UseActions={{Type="Teleport",Conditions="HasStatus('SNEAKING', context.Source)"}}}}
    local medium={Tag={Tags={"HUMANOID","WEIGHT_MEDIUM"}}}
    local halfling={Tag={Tags={"HUMANOID","WEIGHT_SMALL"}}}
    local ok,fits=h.passageUsable("crevice",medium)
    check(not ok and fits=="small","a passage for small characters is not for a medium one, and says who fits")
    check(h.passageUsable("crevice",halfling),"a small character may use a passage for small ones")
    ok,fits=h.passageUsable("burrow",halfling)
    check(not ok and fits=="tiny","a passage for tiny creatures is not for a small one")
    check(h.passageUsable("plainHatch",medium),"a passage without conditions is for anyone")
    check(not h.passageUsable("disabledHatch",medium),"a passage the game disables is not used")
    ok,fits=h.passageUsable("oddCrevice",medium)
    check(not ok and fits==nil,"a condition the mod cannot read keeps the passage out of a plain walk")
    entities.crevice,entities.burrow,entities.plainHatch,entities.disabledHatch,entities.oddCrevice=nil,nil,nil,nil,nil
    Ext.StaticData.Get=get
end
print("World host: "..checks.." visibility, ownership, terrain, route and localization checks passed")
