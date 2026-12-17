-- BG3 adapter for the portable world-navigation module. Every entity read below
-- is filtered by the controlled character's game-owned sight snapshot first.
local M={channel="A11yWorldSight"}
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end
local function copy(p) return p and {p[1],p[2],p[3]} end
local function distance(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
local function uuid(e) return soft(function() return tostring(e.Uuid.EntityUuid) end) end
local function component(e,name) return soft(function() return e[name] end) end
-- Furniture, lights, set dressing and tableware: what fills a room without being a thing to do
-- there (the chapel of the Overgrown Ruins, 2026-12-04: 16 chairs, 13 candles, 24 bedrolls,
-- 8 benches and 11 tables among 206 object lines, the puzzle's cracked stones and levers lost
-- between them; in its kitchen about 45 forks, plates, cups and milk cans among the items).
-- The game has no clutter or junk flag, and the item template's Unimportant could not be read;
-- its object stats say it: every object inherits from a family (Object.txt: OBJ_Chair using
-- _Furniture, OBJ_Candle using _LightSource, a fork using OBJ_KitchenwareGeneric).
local FURNITURE={_Furniture=true,_LightSource=true,_Decoration=true}
local TABLEWARE={"^OBJ_Kitchenware","^OBJ_KitchenInstrument","^OBJ_Plate","^OBJ_Cup$","^OBJ_Bowl$","^OBJ_Bucket$"}
-- What furniture offers is part of being furniture: chairs and benches Sit, bedrolls Lie,
-- candles and braziers StoryUse (live 2026-12-04). Any other use keeps one listed.
local FURNITURE_USES={Sit=true,Lie=true,StoryUse=true}
local lineages={}
-- An entity's stats entry and every entry it inherits from, nearest first; nil without stats.
function M.statsLineage(entity)
    local id=soft(function() return entity.Data.StatsId end)
    if type(id)~="string" or id=="" then return nil end
    if lineages[id] then return lineages[id] end
    local chain,seen,name={},{},id
    while type(name)=="string" and name~="" and not seen[name] do
        seen[name]=true; chain[#chain+1]=name
        name=soft(function() return Ext.Stats.Get(name).Using end)
    end
    lineages[id]=chain
    return chain
end
-- "furniture", "tableware" or nil. An entry of the story's own (QUEST_..., the camp's bedroll)
-- is never either.
function M.clutter(entity)
    local lineage=M.statsLineage(entity)
    if not lineage or lineage[1]:match("^QUEST_") then return nil end
    for _,name in ipairs(lineage) do
        if FURNITURE[name] then
            for _,action in ipairs(soft(function() return entity.UseAction.UseActions end) or {}) do
                if not FURNITURE_USES[tostring(soft(function() return action.Type end))] then return nil end
            end
            return "furniture"
        end
        for _,pattern in ipairs(TABLEWARE) do
            if name:match(pattern) then return "tableware" end
        end
    end
end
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
-- Whether the world HUD is plain enough for the pad's bare buttons: the game's own d-pad
-- belongs to the target cycle and upcasting while an action is readied, and to the radial
-- while it is open. The radial is a screen (Pad.readerScope) and blocks the world already;
-- AreRadialsOpen is checked too. The readied action is CombatHost.armed() on the player
-- of whichever HUD widget is up (the controller HUD has no HotBar). Unreadable: not plain.
local HUD_PLAYERS={"HotBar","Minimap","ActionResources_c"}
local function plainHud(widgets,entity)
    local function prop(o,name) return o and soft(function() return o:GetProperty(name) end) end
    local player
    for _,name in ipairs(HUD_PLAYERS) do
        for _,widget in ipairs(widgets) do
            if not player and widget.name==name then player=prop(prop(widget.node,"DataContext"),"CurrentPlayer") end
        end
    end
    local ui=prop(player,"UIData")
    local combat=_G.WorldUI and _G.WorldUI.combatHost
    local armed=ui and combat and soft(function() return combat.armed(player) end)
    local info={radials=ui and prop(ui,"AreRadialsOpen"),armed=armed and armed.name,
        activeState=ui and tostring(prop(ui,"ActiveState")),
        previewTask=soft(function() return tostring(entity.ClientCharacter.InputController.PreviewTask.TaskType) end)}
    if not ui then info.reason="player state unreadable"
    elseif not combat then info.reason="no combat host"
    elseif info.radials==true then info.reason="radial open"
    elseif armed then info.reason="action readied" end
    return info.reason==nil,info
end
-- The game's camera, from the camera entity's own components (docs/camera-model.md; no picking
-- helper: a crash on 2026-12-02 came while one was read during a pan). LookAt and the eye are
-- the render controller's (ls::CameraComponent); TargetCurrent and the flags are the game
-- camera's (ecl::GameCameraBehavior), logged so a live run can tell which of them marks the pan.
local function vec(v)
    local x,y,z=soft(function() return v[1] end),soft(function() return v[2] end),soft(function() return v[3] end)
    if type(x)=="number" and type(y)=="number" and type(z)=="number" and x==x and y==y and z==z then return {x,y,z} end
end
-- The active game camera; a level can hold others (a cutscene's), so the first is only a fallback.
local function activeCamera()
    local first
    for _,c in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("GameCameraBehavior") end) or {}) do
        first=first or c
        if soft(function() return c.Camera.Active end) then return c,true end
    end
    return first,false
end
local function readCamera()
    local e=activeCamera()
    local b=e and soft(function() return e.GameCameraBehavior end)
    if not b then return nil end
    local controller=soft(function() return e.Camera.Controller end)
    local eye=controller and vec(soft(function() return controller.WorldTransform.Translate end))
    local look=controller and vec(soft(function() return controller.LookAt end))
    local target=vec(soft(function() return b.TargetCurrent end))
    local out={aim=look or target,eye=eye,look=look,target=target,fields={},entity=e}
    for _,name in ipairs({"PlayerInControl","CameraMode","TargetMode","SelectMode","AtLeashLimit","IsMoving","RotationY","Distance"}) do
        local value=soft(function() return b[name] end)
        if value~=nil then out.fields[name]=type(value)=="number" and value or tostring(value) end
    end
    out.fields.FollowTarget=soft(function() return b.FollowTarget end)~=nil
    -- The render controller's eye reads 0,0,0 on the pad (every read on 2026-12-03); a yaw
    -- from it is the bearing of the world origin, a steady 51 degrees on WLD_Main_A, and
    -- turned the wall tones' four directions against the stick. The camera's own RotationY is
    -- the view yaw plus 45 (Whispering Eye's north-up), so it stands in for an unread eye.
    -- We learned the 45 there; the game's own code, traced afterwards (2026-12-10), holds it:
    -- the camera adds 45.0 to the yaw it turns into RotationY (bg3_dx11.exe 0x141e0d790,
    -- constant at 0x14591d100) and takes pi/4 off again when it builds the view (0x141feb9b0).
    if eye and (eye[1]~=0 or eye[2]~=0 or eye[3]~=0) and look then
        local dx,dz=look[1]-eye[1],look[3]-eye[3]
        if dx*dx+dz*dz>0.01 then out.yaw=(math.atan(dx,dz)*180/math.pi)%360 end
    end
    if not out.yaw and type(out.fields.RotationY)=="number" then out.yaw=(out.fields.RotationY-45)%360 end
    return out
end
-- The game's pan mode (left stick click): the look-at point is off the character. Hysteresis,
-- so the camera's own lag behind a walking character never counts as a pan.
local PAN_ON,PAN_OFF,CAMERA_EVERY=3,1.5,0.2
-- How the character stands on the pad, sampled once a second and logged when it changes: the
-- running and previewed task, the camera's modes and whether the character moved. A player
-- who cannot walk shows up as the state that held (heard 2026-12-03: stuck after a Jump).
local MOVEMENT_EVERY,MOVED=1,0.05
-- How long the client may stand in PrepareRunning with nothing but the HUD up before that is
-- called a film: a level load ends in that state too, for a moment, behind its loading screen.
local FILM_AFTER=1.5
-- A move this recent, or a server walk sent this recently, is a walk still under way (h.act).
local WALK_RECENT,WALK_SENT=0.5,1.5
function M.new()
    local api=Ext.Navigation
    local h={visible={},known={},sightAt=-math.huge,requestedAt=-math.huge,sequence=0,
        lastSequence=0,clips={},warnings={},actor=nil,scene=nil,pending={},knownCount=0,loopState={},surfaces={},markers={}}
    function h.time() return Ext.Utils.MonotonicTime()/1000 end
    -- Milliseconds to a microsecond, for timing the parts of a tick (a11y-world, SLOW_MS).
    function h.clock() local micro=Ext.Utils.MicrosecTime; return micro and micro()/1000 or Ext.Utils.MonotonicTime() end
    -- A channel of the layer's log (a11y-log); nil without it, and the caller prints instead.
    function h.logChannel(name) return _G.Log and _G.Log.channel(name,{console=true}) end
    function h.timing(line)
        local log=h.logChannel("world-time")
        if log then log.line(line) else soft(function() Ext.Utils.Print("[world-time] "..line) end) end
    end
    -- Each part of a host call that took a millisecond or more, for a slow tick's log line:
    -- part(name) closes the part since the last one, done() joins them (nil when none did).
    function h.stopwatch()
        local parts,mark,w={},h.clock(),{}
        function w.part(name)
            local now=h.clock(); local ms=now-mark; mark=now
            if ms>=1 then parts[#parts+1]=string.format("%s %.0f",name,ms) end
        end
        function w.done() return #parts>0 and table.concat(parts,", ") or nil end
        return w
    end
    function h.translate(key, fallback)
        return _G.Lang and _G.Lang.t(key, fallback) or fallback or key
    end
    function h.format(key, fallback, ...)
        return _G.Lang and _G.Lang.f(key, fallback, ...) or string.format(fallback, ...)
    end
    function h.plural(count, key, word)
        return _G.Lang and _G.Lang.plural(count, key, word) or (count .. " " .. word .. (count == 1 and "" or "s"))
    end
    function h.diagnostic(kind,data)
        -- Keep user commands and their query results after the console closes.
        -- No per-tile writes: the cursor records a changed outcome or a heartbeat.
        -- Every record goes to the log (a11y-log, channel world-nav): one compact line each, its
        -- time in front, the same record again counted instead of written, and no record ever
        -- dropped. Until 2026-12-09 each was printed as JSON over a hundred lines, 40 to 100 ms a
        -- record, and world-diagnostics.json kept the last 100. A field JSON cannot take is
        -- written as text and said once per kind; one such field lost every command record in
        -- silence on 2026-12-04. h.diagnostics keeps the last hundred for the status and tests.
        local row={kind=kind,at=h.time(),data=data}
        h.diagnostics=h.diagnostics or {}
        h.diagnostics[#h.diagnostics+1]=row
        while #h.diagnostics>100 do table.remove(h.diagnostics,1) end
        local log=h.logChannel("world-nav")
        if log then log.record(kind,data); return end
        soft(function() Ext.Utils.Print("[world-nav] "..kind.." "..Ext.Json.Stringify(data,{Beautify=false})) end)
    end
    function h.speak(text,interrupt) _G.Nav.say(text,interrupt) end
    -- The live test's journal (a11y-playtest); nothing when the module is not loaded.
    function h.playtest(kind,detail) if _G.Playtest then _G.Playtest.record(kind,detail) end end
    function h.loadConfig() return soft(function() return Ext.Json.Parse(Ext.IO.LoadFile("A11y/world-navigation.json")) end) end
    function h.saveConfig(config) Ext.IO.SaveFile("A11y/world-navigation.json",Ext.Json.Stringify(config)) end
    function h.publish(context,chords) return api.SetInputContext(context,chords) end
    function h.release() api.ResetInput() end
    function h.poll() return api.PollInput() end
    function h.held() return api.GetHeldInput() end
    -- Pad chords (the extender's PadInput). Absent on an older extender: no pad then.
    local pad=Ext.Graph and Ext.Graph.SetPadContext and Ext.Graph
    if pad then
        -- One pad context for the whole layer: while a graph screen speaks (a followed controller
        -- screen, its tooltip reader) the pad is the graph's, and the world neither publishes
        -- nor resets, or the two would clear each other every tick.
        local function graphSpeaks() return _G.GraphUI and _G.GraphUI.speaks and _G.GraphUI.speaks() or false end
        function h.padPublish(context,chords) if graphSpeaks() then return false end return pad.SetPadContext(context,chords) end
        function h.padRelease() if not graphSpeaks() then pad.ResetPad() end end
        function h.padPoll() return pad.PollPad() end
        function h.padEnabled(enabled) pad.SetPadEnabled(enabled) end
        function h.padTap(button) return pad.TapPad and pad.TapPad(button) or false end
    end
    -- One of the game's rule numbers from its Data.txt (HighGroundThreshold, ...), or the
    -- fallback when the extender cannot read it. Read once: the stats do not change in play.
    local extraData={}
    function h.extraData(key,fallback)
        if extraData[key]==nil then extraData[key]=tonumber((soft(function() return Ext.Stats.ExtraData[key] end))) or false end
        return extraData[key] or fallback
    end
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
    -- A move in a fight is the game's own click on the ground (a11y-combat-host, moveTo), so the
    -- game walks it and charges the movement; the controller order is refused in a fight.
    function h.combatMove(actor,point)
        local combat=_G.WorldUI and _G.WorldUI.combatHost
        if not actor or not actor.id or type(point)~="table" or not (combat and combat.moveTo) then return false end
        h.diagnostic("combat-move",{actor=actor.id,from=copy(actor.position),to=copy(point)})
        return combat.moveTo(point)==true
    end
    -- A walk leg the controller refused, walked by the server (a11y-world-server, M.walkMove),
    -- which routes to the point again and refuses anything but a short complete route.
    function h.walkMove(actor,point)
        if not actor or not actor.id or type(point)~="table" then return false end
        h.diagnostic("walk-move",{actor=actor.id,from=copy(actor.position),to=copy(point)})
        h.walkSentAt=h.time()
        return soft(function()
            Ext.Net.PostMessageToServer(M.channel,Ext.Json.Stringify({actor=actor.id,walk={point[1],point[2],point[3]}}))
            return true
        end)==true
    end
    function h.walkStop(actor)
        if not actor or not actor.id then return false end
        return soft(function()
            Ext.Net.PostMessageToServer(M.channel,Ext.Json.Stringify({actor=actor.id,stop=true}))
            return true
        end)==true
    end
    -- The people on the game's minimap join what the party sees (h.readMinimapPeople): the
    -- minimap's rule, not line of sight, is what a sighted player has of the people around.
    -- What the server sided stays as it sided it. The minimap is read with the quest markers,
    -- once a second by every scan (h.questRows), not here: this runs on each answer from the
    -- server, and a widget walk there made late answers later. A reading older than
    -- PEOPLE_FRESH is not used, so while the minimap cannot be read (a dialogue, a cutscene)
    -- the people last on it are not kept as seen: the dead, the gone and the sneaking with them.
    local PEOPLE_FRESH=2
    function h.addMinimapPeople(snapshot)
        local cache=h.questCache
        if not cache or cache.scene~=h.scene or type(cache.people)~="table" or h.time()-cache.at>PEOPLE_FRESH then return end
        -- A trader's marker shows at any distance: it counts within the sight range, this
        -- answer's or the last one known. With neither it is left out, and that is said once.
        local range=tonumber(snapshot.sightRange) or h.sightRange
        local me=h.actor and h.actor.position
        local noRange=0
        for _,person in ipairs(cache.people) do
            if snapshot.entities[person.id]==nil then
                local keep=true
                if person.trader then
                    local entity=soft(function() return Ext.Entity.Get(person.id) end)
                    local p=entity and soft(function() return _G.Nav.positionOf(entity) end)
                    if range==nil then noRange=noRange+1 end
                    keep=p~=nil and me~=nil and range~=nil and distance(me,p)<=range
                end
                if keep then snapshot.entities[person.id]=person.kind end
            end
        end
        if noRange~=(h.tradersWithoutRange or 0) then
            h.tradersWithoutRange=noRange
            if noRange>0 then h.diagnostic("minimap-traders-without-range",{count=noRange}) end
        end
    end
    function h.accept(snapshot)
        if type(snapshot)=="table" and snapshot.moveResult then
            h.diagnostic("combat-move-result",{ok=snapshot.ok,why=snapshot.why})
            if not snapshot.ok then h.speak(h.translate("MovementUnavailable","Movement unavailable"),true) end
            return false
        end
        -- What the server read of a usable object (item flags, switch variables), sent when it
        -- changed: logged before the snapshot is judged, since the server sends it once.
        if type(snapshot)=="table" and type(snapshot.states)=="table" then
            for id,state in pairs(snapshot.states) do
                if type(state)=="table" and state.reading then
                    local e=soft(function() return Ext.Entity.Get(id) end)
                    h.diagnostic("object-state-reading",{id=id,name=e and soft(function() return _G.Nav.nameOf(e) end) or nil,
                        reading=state.reading,switch=state.switch,moved=state.moved})
                    state.reading=nil
                end
            end
        end
        if type(snapshot)~="table" or not h.actor or snapshot.actor~=h.actor.id
            or type(snapshot.sequence)~="number" or snapshot.sequence<h.lastSequence or snapshot.sequence>h.sequence then return false end
        if type(snapshot.entities)~="table" or type(snapshot.tiles)~="table" then return false end
        local request=h.pending[snapshot.sequence]
        if not request or request.scene~=h.scene or h.time()-request.at>1.2 then return false end
        h.visible=snapshot.entities; h.lastSequence=snapshot.sequence; h.sightAt=h.time()
        local cut=type(snapshot.cut)=="table" and snapshot.cut or nil
        if (cut~=nil)~=(h.sightCut~=nil) then h.sightCut=cut; h.diagnostic("sight-list-cut",{cut=cut}) end
        h.addMinimapPeople(snapshot)
        if h.noteSeen then h.noteSeen(snapshot.entities) end
        h.states=type(snapshot.states)=="table" and snapshot.states or {}
        if type(snapshot.storyItems)=="table" then h.storyItems={level=h.level,list=snapshot.storyItems} end
        if type(snapshot.questSteps)=="table" then
            local set={}
            for _,key in ipairs(snapshot.questSteps) do if type(key)=="string" then set[key]=true end end
            h.questSteps=set
        end
        if type(snapshot.regions)=="table" then
            h.regions=h.regions or {}
            for id,level in pairs(snapshot.regions) do
                if type(id)=="string" and type(level)=="string" then h.regions[id]=level end
            end
        end
        h.terrainAvailable=snapshot.terrainAvailable~=false
        h.sightRange=type(snapshot.sightRange)=="number" and snapshot.sightRange==snapshot.sightRange
            and math.max(0,math.min(100,snapshot.sightRange)) or nil
        for _,key in ipairs(snapshot.tiles) do
            if type(key)=="string" and not h.known[key] then h.known[key]=true; h.knownCount=h.knownCount+1 end
        end
        for seq in pairs(h.pending) do if seq<=snapshot.sequence then h.pending[seq]=nil end end
        return true
    end
    -- How high a ledge the character gets up or down by walking. The game's route climbs and
    -- drops up to the template's WorldClimbingHeight when IsWorldClimbingEnabled (2.1 m in a
    -- player's click route, as MazzleLib recorded it), and the stick walk does the same: the
    -- walks of 2026-12-08 climbed up to 1.8 m and dropped up to 1.9 m. The Jump spell reaches
    -- no higher than its TargetCeiling (0.8 m), so it raises the limit only for a creature with
    -- little climbing. The extender hands these template values to Lua as plain numbers and
    -- booleans (LuaPush.h, OverrideableProperty); until 2026-12-10 they were read with .Value,
    -- which failed every time, so every character had the fallbacks. 2.1 m when the template
    -- cannot be read: the engine's own default (CharacterTemplate constructor, bg3_dx11.exe
    -- 0x140f62290; step 0.6 at 0x140f62190), which no party template in the game's root
    -- templates changes. Each character's values are logged once, the first
    -- time it is steered.
    local jumpCeiling
    local climbLogged={}
    local function climbHeight(entity,actor)
        if jumpCeiling==nil then
            jumpCeiling=tonumber((soft(function() return Ext.Stats.Get("Projectile_Jump").TargetCeiling end))) or false
        end
        local template=soft(function() return entity.ClientCharacter.Template end)
        local enabled=template and soft(function() return template.IsWorldClimbingEnabled end)
        local climb=template and tonumber((soft(function() return template.WorldClimbingHeight end)))
        if enabled==false then climb=0 elseif not climb then climb=2.1 end
        local height=math.max(actor.stepHeight,climb,jumpCeiling or 0)
        if actor.id and not climbLogged[actor.id] then
            climbLogged[actor.id]=true
            h.diagnostic("climb-height",{name=actor.name,step=actor.stepHeight,climbing=enabled,
                climbHeight=climb,jumpCeiling=jumpCeiling or nil,height=height})
        end
        return height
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
    -- North up, as Mazzle's Whispering Eye keeps it (Client/Navigation/_Init.lua face_north):
    -- the game camera held facing north and its turning stopped, every frame it accepts
    -- input. The stick and the screen then mean the compass, the listener that follows the
    -- camera on the pad stays north, and the wall tones' four directions stay put. RotationY 45
    -- is the view along +Z, north on the journal map. Cutscene and dialogue cameras take no
    -- input and are left alone. Turned off, the camera gets back the turning speeds it had.
    -- Learned from Whispering Eye; where the game keeps each part, traced afterwards
    -- (2026-12-10, bg3_dx11.exe): 45 is the game's own reset angle (0x141fea9e0 writes it) and
    -- the yaw plus 45 (above, in the camera read); the camera's input handler (0x141e0ee20)
    -- turns it only through XRotationSpeed and XRotationSpeedMouse, both fields of the
    -- extender's GameCameraBehavior; the game passes input only to a camera whose Camera
    -- component AcceptsInput (0x141e0b7ab); and it never recomputes RotationY, so a write holds.
    -- The camera auto-rotate option and follow rotation can still turn it, which the write
    -- each frame undoes.
    local function restoreTurning()
        local e,speeds=h.northCamera,h.northSpeeds
        if e and speeds then
            pcall(function() local b=e.GameCameraBehavior; b.XRotationSpeed=speeds[1]; b.XRotationSpeedMouse=speeds[2] end)
        end
        h.northCamera,h.northSpeeds=nil,nil
    end
    function h.keepNorth(enabled)
        if not enabled then restoreTurning(); return end
        local now=h.time()
        local e=h.northCamera
        if not e or not soft(function() return e.Camera.Active end) then
            if e==nil and now-(h.northLookedAt or -math.huge)<1 then return end
            h.northLookedAt=now
            local found,active=activeCamera()
            e=active and found or nil
            if e~=h.northCamera then
                -- The speeds before the first write: those are the ones to give back, to the
                -- camera left behind too.
                restoreTurning()
                h.northCamera=e
                h.northSpeeds=e and soft(function()
                    local b=e.GameCameraBehavior
                    return {b.XRotationSpeed,b.XRotationSpeedMouse}
                end) or nil
            end
            if not e then return end
        end
        if not soft(function() return e.Camera.AcceptsInput end) then return end
        local ok,err=pcall(function()
            local b=e.GameCameraBehavior
            b.RotationY=45; b.XRotationSpeed=0; b.XRotationSpeedMouse=0
        end)
        if not ok and h.northError~=tostring(err) then
            h.northError=tostring(err); h.diagnostic("north-up",{error=h.northError})
        end
    end
    -- The game's own name for an entity, for one the scanner does not hold.
    function h.entityName(entity) return entity and _G.Nav.nameOf(entity) or nil end
    -- The last d-pad press, counted by the graph host for every reader that follows the game.
    function h.padNavPress()
        local graph=_G.GraphHost
        if graph and graph.padNavPress then return graph.padNavPress() end
    end
    function h.context()
        -- An A counts only if it came while the world was read: one pressed on a screen or in
        -- dialogue is taken here, before any of them returns.
        local confirmSerial=_G.Pad and _G.Pad.confirmSerial
        local pressedA=confirmSerial~=nil and h.confirmSeen~=nil and confirmSerial~=h.confirmSeen
        h.confirmSeen=confirmSerial
        local watch=h.stopwatch(); local part=watch.part
        local function blocked(reason)
            -- A screen over the world (loot, dialogue, a menu) is a followed interaction under way;
            -- the game losing focus ends the watch unsaid.
            if h.actWatch then
                local away=reason=="game unfocused or controller input"
                h.followAct(not away,away)
            end
            if h.reason~=reason then h.diagnostic("context",{reason=reason}) end
            h.reason=reason; part("blocked"); h.contextParts=watch.done(); return nil
        end
        -- Readable on the keyboard or the pad; only the keyboard gets the key context.
        local keyboard=api.CanOwnInput()
        -- No world before the game runs. The opening film plays after the difficulty screen
        -- over the character creation level, with the character in it and the HUD widgets in
        -- the tree, so everything below read it as the world: the cues sounded and a walk
        -- moved the character behind the film (heard 2026-12-10). The client stands in
        -- PrepareRunning for the whole film (not in Movie: logged live the same day), and the
        -- extender itself counts a session as loaded only from Running or Paused. A level
        -- load passes through PrepareRunning too, behind its loading screen; a film is that
        -- state held with only the HUD up, and it is said once, with the way out.
        local state=soft(function() return tostring(Ext.Utils.GetGameState()) end)
        if state~=h.gameState then
            h.gameState=state; h.gameStateAt=h.time(); h.filmSaid=nil
            h.playtest("game-state",{state=state})
        end
        if state=="PrepareRunning" or state=="Movie" then
            if not h.filmSaid and h.time()-h.gameStateAt>=FILM_AFTER
                and _G.Pad.readerScope(_G.Pad.findWidgets())=="world" then
                h.filmSaid=true
                h.playtest("film",{state=state})
                h.speak(keyboard and h.translate("FilmPlayingEscapeSkips","A film is playing; Escape skips it")
                    or h.translate("FilmPlaying","A film is playing"))
            end
            return blocked("game not running yet")
        end
        if not keyboard and not (pad and pad.CanOwnPad()) then return blocked("game unfocused or controller input") end
        if _G.GraphUI and _G.GraphUI.owns() then return blocked("graph screen owns input") end
        if _G.Pad.editing then return blocked("text editing") end
        part("gate")
        local widgets=_G.Pad.findWidgets()
        -- The WorldContextMenu widget is always present on the HUD. Only its
        -- attached popup's IsOpen property means that the player opened a menu.
        if _G.Pad.contextPopup(widgets) then return blocked("context menu open") end
        for _,widget in ipairs(widgets) do
            if widget.visible~=false and (widget.name=="Dialogue" or widget.name=="Dialogue_c") then return blocked("dialogue screen") end
        end
        if _G.Pad.readerScope(widgets)~="world" then return blocked("screen is not world HUD") end
        part("widgets")
        local entity=_G.Nav.me(); local p=entity and _G.Nav.positionOf(entity); local id=entity and uuid(entity)
        if not p or not id then return blocked("no controlled character") end
        part("character")
        local plain,hud=plainHud(widgets,entity)
        if plain~=h.plain or hud.reason~=(h.hud and h.hud.reason) then h.diagnostic("pad-hud",{plain=plain,hud=hud}) end
        h.plain,h.hud=plain,hud
        part("hud")
        -- On the pad: the camera gives the listener's facing and, panned, the cursor.
        local camera,aim,yaw
        if not keyboard then
            local now=h.time()
            if not h.cameraAt or now-h.cameraAt>=CAMERA_EVERY then h.cameraAt=now; h.camera=soft(readCamera) end
            camera=h.camera
        end
        if camera and camera.aim then
            local dx,dz=camera.aim[1]-p[1],camera.aim[3]-p[3]
            local away=math.sqrt(dx*dx+dz*dz)
            local pan=away>(h.pan and PAN_OFF or PAN_ON)
            if pan~=(h.pan==true) then
                h.diagnostic("pan-mode",{pan=pan,distance=away})
            end
            h.pan=pan; aim=pan and camera.aim or nil; yaw=camera.yaw
        elseif h.pan then h.diagnostic("pan-mode",{pan=false,reason=keyboard and "keyboard" or "camera unreadable"}); h.pan=false end
        part("camera")
        -- In a fight, on our turn, the game's selector is up (SelectMode): the left stick moves
        -- the look-at point over the ground and A walks there. The stick never walks the
        -- character in a fight (movement-state, 2026-12-03: no MoveController in the fight).
        local selector=camera and camera.fields and camera.fields.SelectMode=="true" and camera.aim or nil
        if not keyboard and (not h.movementAt or h.time()-h.movementAt>=MOVEMENT_EVERY) then
            h.movementAt=h.time()
            local controller=soft(function() return entity.ClientCharacter.InputController end)
            local function taskType(name) return soft(function() local t=controller[name]; return t and tostring(t.TaskType) end) or "none" end
            local last=h.movementAtPosition
            local moved=last~=nil and ((p[1]-last[1])^2+(p[3]-last[3])^2)^0.5>MOVED
            h.movementAtPosition=copy(p)
            local fields=camera and camera.fields or {}
            local state={running=taskType("RunningTask"),preview=taskType("PreviewTask"),moving=moved,
                cameraMode=fields.CameraMode,selectMode=fields.SelectMode,targetMode=fields.TargetMode,pan=h.pan==true}
            local key=""
            for _,name in ipairs({"running","preview","moving","cameraMode","selectMode","targetMode","pan"}) do key=key..tostring(state[name]).."|" end
            if key~=h.movementKey then
                h.movementKey=key; state.character=copy(p)
                h.diagnostic("movement-state",state)
            end
        end
        part("movement state")
        local flags=soft(function() return tostring(entity.ClientCharacter.Flags) end) or ""
        if flags:find("InDialog",1,true) then return blocked("character in dialogue") end
        local level=soft(function() return tostring(entity.Level.LevelName) end) or _G.Nav.levelName()
        if not level then return blocked("no character level") end
        if h.reason then h.diagnostic("context",{reason="world HUD active"}) end
        -- A dialogue changes the world (things handed over, people gone, doors unlocked).
        if h.reason=="dialogue screen" or h.reason=="character in dialogue" then h.forgetFacts() end
        h.reason=nil
        -- The scene is the level and the character: what is seen and the routes from where one
        -- stands are that character's. What belongs to the level (its fog map, the unexplored
        -- openings and whether the party can walk to them, its doors and story items) is kept by
        -- h.level across F1-F4: each switch threw it all away, and the opening search's 29 routes
        -- (1.7 s of work) ran again over the frames after it (live 2026-12-13).
        local scene=level.."/"..id
        if h.scene~=scene then
            local sameLevel=(h.level or h.scene and h.scene:match("^(.*)/[^/]*$"))==level
            h.scene=scene; h.level=level; h.visible={}; h.states={}; h.known={}; h.knownCount=0; h.sightAt=-math.huge
            if not sameLevel then
                h.playtest("level",{level=level})
                if h.noteLevel then h.noteLevel(level) end
            end
            h.requestedAt=-math.huge; h.lastSequence=0; h.pending={}; h.terrainAvailable=nil; h.sightRange=nil
            if sameLevel then
                -- Whether an opening is reached was asked for one character (h.reaches from where
                -- it stands, a rooftop or a ledge): each keeps its own, given back when it is chosen again.
                h.reachableBy=h.reachableBy or {}
                if h.reachableActor then h.reachableBy[h.reachableActor]=h.reachable end
                h.reachable=h.reachableBy[id] or {}
                h.forgetFacts(nil,true)
            else
                -- Every character's unexplored search is of the level left: dropped here, not only
                -- in h.frontier, which sees the old level only through the selected one's search.
                h.storyItems=nil; h.storyRequestedAt=nil; h.forgetFacts()
                h.frontierCache=nil; h.frontierBy={}; h.frontierBorrowed=nil
            end
            h.reachableActor=id
        end
        part("level")
        local combat=component(entity,"CombatParticipant")
        -- On the pad, the creature or object the game's own target cycle (the d-pad) has
        -- selected: GetPickingHelper(1).Selection.field_0_Entity, its place in the cycle in
        -- field_8_TurnOrder (read live by the old reader since 2026-08).
        local target,hovered,selectable,confirm
        if not keyboard then
            local pick=soft(function()
                local ph=Ext.ClientUI.GetPickingHelper(1)
                if not ph then return nil end
                local out={target=ph.Selection and ph.Selection.field_0_Entity}
                -- While an action is readied: how many the cycle holds, and what the game hovers
                -- (out of a fight the cycle stayed empty while the d-pad was pressed, 2026-12-04).
                -- The hover counts only when the cycle holds it: with an action just readied the
                -- game rests its hover on the character itself, which an attack cannot target,
                -- and the first press said it with "Target cannot be self" (2026-12-05, every
                -- Sneak Attack). One the cycle holds may be the character (Mage Armour on Gale).
                if hud.armed then
                    out.selectable=#ph.SelectableObjects
                    local hover=ph.Inner.Inner[1]
                    local hovered=hover.Character or hover.Item
                    local id=hovered and uuid(hovered)
                    if id then
                        for _,entry in ipairs(ph.SelectableObjects) do
                            if uuid(entry.field_0_Entity)==id then out.hovered=hovered; break end
                        end
                    end
                end
                return out
            end) or {}
            target=pick.target
            -- What the game hovers while an action is readied: a cycle of one holds its target
            -- there, with no Selection (Mage Armour by Gale, 2026-12-04); a11y-world says it.
            hovered=pick.hovered
            selectable=pick.selectable
            -- The game's A with an action readied, for a11y-world to say a refusal.
            confirm=pressedA and hud.armed and true or nil
        end
        part("picking")
        h.actor={entity=entity,id=id,position=p,name=_G.Nav.nameOf(entity) or h.translate("h96f6b1b9g8bb5g41ccgaac1g8d71aebf1095", "Character"),
            context=scene,keyboard=keyboard,plain=plain,aim=aim,selector=selector,yaw=yaw,target=target,hovered=hovered,selectable=selectable,confirm=confirm,stick=not keyboard and _G.Pad and _G.Pad.leftStickPushed and _G.Pad.leftStickPushed() or nil,armed=hud.armed,radials=hud.radials==true,combat=combat and soft(function() return combat.CombatHandle end)~=nil,movement=movement(entity),
            stepHeight=tonumber((soft(function() return entity.ClientCharacter.Template.MovementStepUpHeight end))) or 0.6}
        h.actor.climbHeight=climbHeight(entity,h.actor)
        part("actor")
        -- A jump of more than 15 m between two ticks is a door or ladder that carries the party
        -- (h.noteJump finds which, and its way back).
        -- Only the same character's last place: F1-F4 to a companion 15 m off was taken for a
        -- door that carried the party, wrote a false way back and threw away every kept route,
        -- which the unexplored search then asked again (2026-12-13, a switch felt seconds slow).
        local before=h.lastPositionId==id and h.lastPosition or nil
        h.lastPosition=copy(p); h.lastPositionId=id
        -- When the character last moved, for h.act to tell a walk from any other inactive controller.
        if before and distance(before,p)>0.01 then h.movedAt=h.time() end
        if before and h.lastPositionScene==scene and distance(before,p)>15 then soft(function() h.noteJump(before,p) end); h.forgetFacts() end
        -- A fight beginning keeps which unexplored openings the party can walk to: nothing on
        -- the way changed, and asking all 40 again cost 1 to 3 s in one tick, after which the
        -- sight answer was too old for a list ("World visibility unavailable"; fight of
        -- 2026-12-09, the cache kept nothing in 50 of 51 searches). Its end forgets them.
        if h.actor.combat~=h.lastFight then
            local begins=h.actor.combat and not h.lastFight
            h.lastFight=h.actor.combat; h.forgetFacts(nil,begins)
        end
        h.lastPositionScene=scene
        part("jump")
        local now=h.time()
        if now-h.requestedAt>=0.4 then
            h.sequence=h.sequence+1; h.requestedAt=now
            h.pending[h.sequence]={scene=scene,at=now}
            for seq,request in pairs(h.pending) do if now-request.at>1.2 then h.pending[seq]=nil end end
            -- Every 3 s two questions ride along: the level's story items while the quest
            -- helper wants them, and which steps of the open quests the story has reached.
            local due=now-(h.storyRequestedAt or -math.huge)>=3
            local story=due and h.storyWanted==true
            local quests=due and h.questAsk and #h.questAsk>0 and h.questAsk or nil
            -- And the levels of an open objective's objects the client does not hold.
            local regions=due and h.regionAsk and #h.regionAsk>0 and h.regionAsk or nil
            if story or quests or regions then h.storyRequestedAt=now end
            Ext.Net.PostMessageToServer(M.channel,Ext.Json.Stringify({actor=id,sequence=h.sequence,story=story or nil,
                quests=quests,regions=regions}))
        end
        if now-h.sightAt>1.2 then h.visible={} end
        part("sight request")
        h.advanceRooms()
        part("rooms")
        h.advanceJobs()
        part("background work")
        h.followAct(false,false)
        h.contextParts=watch.done()
        return h.actor
    end
    -- The game's own name and description of a surface type (its surface templates).
    function h.surfaceName(surfaceType)
        if not h.surfaceNames then
            h.surfaceNames={}
            for _,template in ipairs(soft(function() return api.GetSurfaceTemplates() end) or {}) do
                h.surfaceNames[tostring(template.SurfaceType)]={name=translated(template.DisplayName),description=translated(template.Description)}
            end
        end
        return h.surfaceNames[surfaceType] or {}
    end
    -- A hazardous surface (fire, acid, poison cloud...) at a point of explored ground, by the
    -- game's name, or nil. Ground the fog still hides says nothing (a sighted player sees no
    -- flames there either).
    function h.hazardAt(point)
        local p,key,ground,cloud=api.SampleSurface(point)
        if not p or not key or h.fogAt(p)==false then return nil end
        for _,surfaceType in ipairs({tostring(ground),tostring(cloud)}) do
            if hazardous[surfaceType] then
                return h.surfaceName(surfaceType).name or h.translate("HazardousSurface", "Hazardous surface"),surfaceType
            end
        end
    end
    -- The hazard a route ends in or crosses (its nodes from the start), sampled each metre for
    -- the first 60 m: { name, at = metres walked to it, ends = true when the route ends in it }.
    -- Ending in one is the worse case and outranks crossing another; the hazard the walker
    -- already stands in is not news until the route has left it (WH40KRTAccess's path
    -- preview: "Ends in fire" over "Crosses fire", the starting tile skipped).
    function h.hazardOnRoute(nodes,from)
        if type(nodes)~="table" or not from or #nodes==0 then return nil end
        local final=h.hazardAt(nodes[#nodes])
        if final then
            local total,last=0,from
            for _,node in ipairs(nodes) do total=total+distance(last,node); last=node end
            return {name=final,at=total,ends=true}
        end
        local leaving=h.hazardAt(from)
        local walked,last=0,from
        for _,node in ipairs(nodes) do
            local seg=distance(last,node)
            local steps=math.max(1,math.floor(seg))
            for i=1,steps do
                local f=i/steps
                local point={last[1]+(node[1]-last[1])*f,last[2]+(node[2]-last[2])*f,last[3]+(node[3]-last[3])*f}
                local name=h.hazardAt(point)
                if name and name~=leaving then return {name=name,at=walked+seg*f} end
                if not name then leaving=nil end
            end
            walked=walked+seg; last=node
            if walked>60 then break end
        end
    end
    function h.surface(point)
        local p,key,flags=api.SampleSurface(point)
        local function rejected(reason,hit)
            h.lastSurface={accepted=false,reason=reason,point=copy(point),sample=copy(p),flags=not p and flags or nil,
                hit=hit and copy(hit.Position),physicsGroup=hit and tostring(hit.PhysicsGroup)}
            return nil
        end
        if not p or not key then return rejected(key or "no walkable navigation tile") end
        -- With the game's fog grid, any walkable ground is browsable, as in WrathAccess:
        -- fog does not stop the cursor, it is reported (fog cue, "fog of war"), and the
        -- second result says the ground is still under fog. The physics sight check below
        -- is only the fallback when the fog grid cannot be read.
        local fog=h.fogAt(p)
        if fog==false then
            h.lastSurface={accepted=true,fogged=true,point=copy(point),sample=copy(p),key=key}
            return copy(p),true
        end
        if fog==nil and not h.known[key] then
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
    -- The ground's material at a point, the AI grid tile's (the fork's SampleTile): Stone, Wood,
    -- Grass and the rest of MaterialType. Nil where the tile has none, or on an extender without it.
    function h.groundMaterial(point)
        if not api.SampleTile then return nil end
        local info=soft(function() return api.SampleTile(point) end)
        local material=info and soft(function() return info.Material end)
        material=material~=nil and tostring(material) or nil
        if material=="Unassigned" then return nil end
        return material
    end
    -- One footstep on that material from our own bank, BG3ACCESS_FOOTSTEPS (built by
    -- tools/build-footstep-bank.py): the game's recordings for a heavy character running,
    -- copied in 2D and without audio, so the step is heard from the centre, as the cursor's own,
    -- the way WrathAccess's listener on the cursor hears its terrain sound. It is posted on the
    -- steered character's own sound object: a 2D sound does not care where its object stands,
    -- but only an object the game listens to is heard (on the HUD, Listener and PlayerEmitter
    -- objects every post was answered true and none was heard, 2026-12-09). Level is
    -- VeryQuiet, Quiet or Medium. A material with no step of its own (Book, Scroll, Snow,
    -- FoodSolid have only an empty recording) steps as Stone.
    local BANK="BG3ACCESS_FOOTSTEPS"
    function h.footstep(material,level)
        if h.footstepBank==nil then
            -- The game finds the bank by its registration but does not load it itself.
            h.footstepBank=soft(function() return Ext.Audio.LoadBank(BANK) end)==true
            h.diagnostic("footstep-bank",{bank=BANK,loaded=h.footstepBank})
        end
        if not h.footstepBank then return false end
        local object=h.actor and h.actor.entity
        if not object then return false end
        local function post(m) return soft(function() return Ext.Audio.PostEvent(object,"BG3A_Footstep_"..m.."_"..(level or "Medium")) end)==true end
        return post(material) or material~="Stone" and post("Stone")
    end
    function h.trace(from,to)
        h.lastTrace={from=copy(from),to=copy(to),reason="complete"}
        local d=distance(from,to); if d<0.001 then h.lastTrace.position=copy(from); return copy(from) end
        local steps=math.min(100,math.max(1,math.ceil(d/0.2))); local last=copy(from)
        for i=1,steps do
            local fraction=i/steps
            local p=h.surface({from[1]+(to[1]-from[1])*fraction,last[2],from[3]+(to[3]-from[3])*fraction})
            -- The cursor goes up and down what the character climbs and drops by walking.
            if not p or math.abs(p[2]-last[2])>(h.actor and h.actor.climbHeight or 2.1)+0.02 then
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
    -- near: reach a point that is not itself walkable ground (a quest marker above a pod)
    -- within this many metres, in full 3D. horizon: the search's SearchHorizon when not the
    -- game's default 32000 (see h.reach).
    -- doors: search through doors the character cannot open on its way (CheckLockedDoors off;
    -- GO Mods' finding, verified there 2026-09-24: the grove's portcullis fails the search
    -- otherwise), to tell which door shuts the way (h.doorOnWay). Never walked as it stands.
    -- source: plan from that point instead of where the character stands (SourceAdjusted, which
    -- the game's search starts from; see the radar's nav.path).
    function h.path(from,to,entity,target,near,horizon,doors,source)
        local began=h.time()
        local path=Ext.Level.BeginPathfindingImmediate(entity,to)
        local weighted
        if not path then h.lastPath={from=copy(from),to=copy(to),reason="path allocation failed"}; return nil end
        local ok,result=pcall(function()
            -- The extender's request leaves ladders off; the player's own walk climbs them.
            -- Without this the Nautiloid's upper deck (helm, Shadowheart's pod) had no route
            -- from the lower deck (2026-11-27: 63 m and 101 m with ladders, none without).
            path.CanUseLadders=true
            -- Passages too (items with ItemPortal: hatches, stone doors, burrows), out of a fight,
            -- as GO Mods' requests do. The game's own move order walks a route through one by
            -- itself (live 2026-12-13, WLD_Main_A: Tav went down the wooden hatch 0b0b8659 on a
            -- plain move order to its far side), so our answer is the click's answer. In a fight
            -- the turn's movement is counted on the plain route, and the game keeps passages
            -- out of it (CanUseCombatPortals), so they stay off there: set both ways, as a
            -- request from the game's pool keeps its last user's settings (below).
            local fighting=soft(function() return entity.CombatParticipant.CombatHandle end)~=nil
            path.CanUsePortals=not fighting
            -- A request comes from the game's pool with the last user's settings (live
            -- 2026-12-13: IsBidirectionalSearch true on one request, false on the next, and a
            -- SearchHorizon2 of 5971 left over), so the search is set as a fresh one and the
            -- game's click searches are: both ends, no second horizon.
            path.IsBidirectionalSearch=true; path.SearchHorizon2=0
            path.SearchHorizon=horizon or 32000
            if doors then path.CheckLockedDoors=false end
            if source then path.SourceOriginal=source; path.SourceAdjusted=source end
            -- Out of a fight, the player's weighting: dangerous surfaces by the character's own
            -- influences (fire, acid; immunities count), traps, obstacles and characters in the
            -- way cost more, so the route keeps off them where it can, as a sighted player's
            -- click-walk does. Our extender adds the surface cost the upstream port dropped and
            -- fills the influences from the character (external/bg3se, Ai.inl). In a fight the
            -- route stays the game's plain one, as its movement costs are counted on it.
            if not fighting and path.UsePlayerWeighting then
                weighted=soft(function() path:UsePlayerWeighting(); return true end) or false
            end
            -- Keep the game's entity approach calculation for an object.
            -- Bare ground needs the precise coordinate query instead.
            if target then path.Target=target
            elseif near then path.CloseEnoughMin=0; path.CloseEnoughMax=near
            else path.CloseEnoughMin=0; path.CloseEnoughMax=0.25 end
            local found=Ext.Level.FindPath(path)
            -- A node carrying a portal entity is a ladder climb (the entity has the Ladder
            -- component) or a passage. A passage's node stands at the item on this side and the
            -- next node is already on the far side, which may be hundreds of metres off in the
            -- level's coordinates (an interior): that step is no walk. So nodes holds the route up
            -- to the first passage, the part the legs are cut from; the rest is walked after it
            -- by the game. passages lists each one: its item, where it stands, where it lands.
            local nodes,all,ladders,seenPortal,passages={},{},0,{},{}
            local crossings={}
            for i,node in ipairs(path.Nodes) do
                all[i]=copy(node.Position)
                local portal=node.Portal and tostring(node.Portal)
                if portal and portal~="" and not portal:find("0000000000000000",1,true) and not seenPortal[portal] then
                    seenPortal[portal]=true
                    local ladder=soft(function() return node.Portal.Ladder~=nil end)
                    if ladder==false and i<#path.Nodes then
                        crossings[i]=true
                        passages[#passages+1]={id=uuid(node.Portal),position=copy(node.Position),
                            landing=copy(path.Nodes[i+1].Position)}
                    else ladders=ladders+1 end
                end
            end
            local cut=#all
            for i=1,#all do if crossings[i] then cut=i; break end end
            for i=1,cut do nodes[i]=all[i] end
            local endpoint=all[#all]
            local gap=endpoint and distance(endpoint,to)
            -- An object approach ends within the game's interaction range in full 3D:
            -- Shadowheart's pod hangs 2.3 m above the floor the game approaches it from.
            -- Another deck (4 m and more away) still fails.
            local reach=(tonumber(path.CloseEnoughMax) or 3.5)+0.5
            local atDestination=endpoint and (target and gap<=reach or near and gap<=near+0.5 or not target and gap<0.6)
            local reached=found==true and path.DestinationReached==true and atDestination
            h.lastPath={from=copy(from),to=copy(to),found=found,destinationReached=path.DestinationReached,
                searchComplete=path.SearchComplete,errorCause=path.ErrorCause,nodes=#nodes,endpoint=endpoint,gap=gap,
                targetAdjusted=copy(path.TargetAdjusted),sourceAdjusted=copy(path.SourceAdjusted),
                targetEntity=target and uuid(target),
                closeEnoughMin=path.CloseEnoughMin,closeEnoughMax=path.CloseEnoughMax,reached=reached==true,
                horizon=horizon,doors=doors or nil,weighted=weighted}
            local cost=0; local last=from
            for i,p in ipairs(all) do
                if not crossings[i-1] then cost=cost+distance(last,p) end
                last=p
            end
            -- Keep geometric distance separate from authoritative movement cost;
            -- the game controller owns difficult-terrain, jump and action costs.
            return {reached=reached==true,cost=cost,nodes=nodes,destination=endpoint,straight=#all<=2 and reached==true,
                ladders=ladders,passages=#passages>0 and passages or nil,errorCause=tonumber(tostring(path.ErrorCause))}
        end)
        Ext.Level.ReleasePath(path)
        if not ok then h.lastPath={from=copy(from),to=copy(to),reason=tostring(result)} end
        h.lastPath.durationMs=(h.time()-began)*1000
        return ok and result or nil
    end
    -- While the character is hidden (the game's SNEAKING status), what a spot would be like for
    -- it: the light there (Obscurity 1 clear, 2 lightly, 3 heavily obscured, as the cursor's sun
    -- shows it) and, for each creature not on our side within the sneak cones' 30 m, whether the
    -- spot lies in its sight (cone, range and line of sight, the game's own tests through the
    -- fork's Ext.Navigation.SightAt, the character as the one standing there), how far, and its
    -- darkvision. nil when not hidden or the
    -- extender cannot ask. The rule that turns this into "seen" or "Stealth check" is
    -- a11y-world's (docs/world-navigation.md, "Hidden").
    local CONE_REACH=30
    function h.stealthAt(point,items)
        local me=h.actor and h.actor.entity
        if not point or not me or not (api and api.SightAt) then return nil end
        local hidden=soft(function()
            for _,name in pairs(me.StatusContainer.Statuses) do if tostring(name)=="SNEAKING" then return true end end
        end)
        if not hidden then return nil end
        local ok,own,why=pcall(api.SightAt,me,point)
        local out={light=ok and type(own)=="table" and tonumber(own.Obscurity) or nil,watchers={}}
        -- Logged when the answer changes: the light here beside the game's own value where the
        -- character stands (Darkness.Obscurity), and every creature's reply.
        local log={point=point,light=out.light,lightReason=not out.light and tostring(ok and why or own) or nil,
            standing=soft(function() return me.Darkness.Obscurity end),watchers={}}
        for _,item in ipairs(items or {}) do
            if (item.kind=="enemies" or item.kind=="neutrals") and item.entity and item.position
                and distance(item.position,point)<=CONE_REACH then
                local fine,r,reason=pcall(api.SightAt,item.entity,point,me)
                if fine and type(r)=="table" then
                    out.watchers[#out.watchers+1]={name=item.name,inSight=r.InPyramid==true and r.LineOfSight==true,
                        distance=tonumber(r.Distance) or distance(item.position,point),
                        darkvision=tonumber(r.DarkvisionRange) or 0}
                    log.watchers[#log.watchers+1]={name=item.name,pyramid=r.InPyramid,los=r.LineOfSight,
                        distance=r.Distance,sight=r.Sight,fov=r.FOV,darkvision=r.DarkvisionRange}
                else log.watchers[#log.watchers+1]={name=item.name,reason=tostring(fine and reason or r)} end
            end
        end
        local said={tostring(out.light)}
        for _,w in ipairs(out.watchers) do said[#said+1]=w.name..(w.inSight and "+" or "-") end
        local key=table.concat(said,"|")
        if key~=h.stealthLogged then h.stealthLogged=key; h.diagnostic("stealth-at",log) end
        return out
    end
    -- A target can stand where nobody walks: live 2026-11-30, a quest character 160 m away
    -- stood on a rock 4 m above the ground (heights 26.7 and 22.8 at her spot). Every route to
    -- her, as an entity or a point, failed (ErrorCause 1), while the ground below and around
    -- her had routes of 110-130 nodes. So when the route to the target fails, go to the
    -- nearest walkable ground the game routes to: every height under the target first, then
    -- rings of 1.5, 3 and 5 m. Only the game's own path search decides; the result's
    -- `approach` says the end is near the target, not at it.
    --
    -- A long winding route can need more search than the game's default allows (GO Mods'
    -- BG3 Access measured it in the Blighted Village, 2026-09-26: the teahouse, the goblin
    -- camp and Halsin's marker failed with ErrorCause 1 at the default 32000 tiles and were
    -- found at 64000 and above, the teahouse 1088 nodes in 47 ms; a search that cannot
    -- succeed stops when the reachable ground runs out, about 50 ms at any larger horizon).
    -- ErrorCause 1 is also a point off the grid, which fails at once. So a walk or a quest
    -- target that fails that way is asked once more with LONG_HORIZON, and so is the ground
    -- around it. The radar and the cursor's pings keep their own small horizons.
    --
    -- The ground around it is one search, not one per point (2026-12-13): the game's own
    -- "close enough" (CloseEnoughMax, in full 3D, as an object approach reaches a pod hanging
    -- 2.3 m up) ends the route on any ground within AROUND metres of the target. Until then
    -- every height under the target and rings of 1.5, 3 and 5 m were asked one by one, each a
    -- whole search of the ground the party can reach: live on WLD_Main_A, two targets with no
    -- way there cost 2.1 and 2.7 s for 25 and 27 searches and found nothing, where one wide
    -- search failed in 80-140 ms; that was the guide's 1.6 s freeze (log-022). The rings stay
    -- only for a target whose wide search did not run at all (off the grid, under FAST_FAIL ms),
    -- and stop after RING_BUDGET seconds. A background search (Ext.Level.BeginPathfinding) is
    -- no cure: the game gives it a few ms a frame, so 25 at once took 16 s (live, same day).
    local RINGS={1.5,3,5}
    local LONG_HORIZON=256000
    local AROUND,FAST_FAIL,RING_BUDGET=6,10,0.3
    function h.reach(from,to,entity,target,near)
        local route=h.path(from,to,entity,target,near)
        if route and route.reached then return route end
        local horizon
        if route and route.errorCause==1 then
            local shortMs=h.lastPath and h.lastPath.durationMs
            horizon=LONG_HORIZON
            local long=h.path(from,to,entity,target,near,horizon)
            h.diagnostic("route-horizon",{to=copy(to),shortMs=shortMs,longMs=h.lastPath and h.lastPath.durationMs,
                reached=long and long.reached==true,errorCause=long and long.errorCause,nodes=long and long.nodes and #long.nodes})
            if long and long.reached then return long end
            if long then route=long end
        end
        local tried=1
        local wide=h.path(from,to,entity,nil,math.max(near or 0,AROUND),horizon)
        local wideMs=h.lastPath and h.lastPath.durationMs or 0
        if wide and wide.reached then wide.approach=true; return wide end
        if wideMs>=FAST_FAIL then
            h.lastReach={to=copy(to),tried=tried,wideMs=wideMs}
            return route
        end
        local began=h.time()
        local function try(point)
            if h.time()-began>RING_BUDGET then return nil end
            tried=tried+1
            local r=h.path(from,point,entity,nil,1,horizon)
            if r and r.reached then r.approach=true; return r end
        end
        local under={}
        for _,y in ipairs(h.heights(to[1],to[3]) or {}) do under[#under+1]=y end
        table.sort(under,function(a,b) return math.abs(a-to[2])<math.abs(b-to[2]) end)
        for _,y in ipairs(under) do
            if math.abs(y-to[2])>0.3 then local r=try({to[1],y,to[3]}); if r then return r end end
        end
        for _,radius in ipairs(RINGS) do
            for k=0,7 do
                local a=k*math.pi/4; local x,z=to[1]+radius*math.cos(a),to[3]+radius*math.sin(a)
                local best
                for _,y in ipairs(h.heights(x,z) or {}) do
                    if not best or math.abs(y-to[2])<math.abs(best-to[2]) then best=y end
                end
                if best then local r=try({x,best,z}); if r then return r end end
            end
        end
        h.lastReach={to=copy(to),tried=tried}
        return route
    end
    -- A route's answer is kept for ROUTE_FOR seconds while the party stays within ROUTE_MOVE
    -- metres of where it was asked: saying the same far target again searched again, and a
    -- target with no way there tried the ground around it too, 470 to 700 ms on every switch
    -- back to it (2026-12-07). A target found unreachable stays so within ROUTE_FAR metres.
    -- Kept routes go with the kept facts (the game's events on the target, an item destroyed
    -- anywhere, a scene change, a jump, a fight beginning or ending, a dialogue's end) and for
    -- FRESH_AFTER_ACT seconds after the layer acts. A kept answer the next search contradicts
    -- is logged.
    local ROUTE_FOR,ROUTE_MOVE,ROUTE_FAR=10,1,10
    h.routes={}
    local function routeKey(kind,to,target,near)
        return string.format("%s|%.1f|%.1f|%.1f|%s|%s",kind,to[1],to[2],to[3],target and uuid(target) or "",tostring(near or ""))
    end
    function h.keptRoute(kind,from,to,entity,target,near)
        local now=h.time()
        local key=routeKey(kind,to,target,near)
        local kept=h.routes[key]
        if kept and now<kept.due and not (h.routesFreshUntil and now<h.routesFreshUntil) then
            local moved=distance(kept.from,from)
            if moved<=ROUTE_MOVE or not kept.reached and moved<=ROUTE_FAR then return kept.route end
        end
        local route=(kind=="reach" and h.reach or h.path)(from,to,entity,target,near)
        local reached=route and route.reached==true or false
        if kept and kept.reached~=reached and distance(kept.from,from)<=ROUTE_FAR then
            h.diagnostic("route-changed",{to=copy(to),was=kept.reached,now=reached,age=now-kept.at,kind=kind})
        end
        h.routes[key]={route=route,reached=reached,from=copy(from),at=now,due=now+ROUTE_FOR}
        return route
    end
    -- The doors of the level (the client's IsDoor entities), kept per scene: where each stands,
    -- in 4 m cells for the route walk below.
    local DOOR_CELL,DOOR_NEAR=4,2
    function h.levelDoors()
        if h.doorsScene==h.level and h.doorCells then return h.doorCells end
        local cells={}
        for _,e in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("IsDoor") end) or {}) do
            local id=uuid(e); local p=id and _G.Nav and _G.Nav.positionOf and _G.Nav.positionOf(e)
            if p then
                local key=math.floor(p[1]/DOOR_CELL)..","..math.floor(p[3]/DOOR_CELL)
                local cell=cells[key] or {}; cells[key]=cell
                cell[#cell+1]={id=id,position=copy(p),entity=e}
            end
        end
        h.doorsScene,h.doorCells=h.level,cells
        return cells
    end
    -- The first door the game's route crosses, within DOOR_NEAR metres of one of its nodes,
    -- and how far along the route it stands.
    function h.firstDoorOn(nodes,from)
        local cells=h.levelDoors()
        local walked,last=0,from
        for _,p in ipairs(nodes or {}) do
            walked=walked+distance(last,p); last=p
            local cx,cz=math.floor(p[1]/DOOR_CELL),math.floor(p[3]/DOOR_CELL)
            local best,bd
            for dx=-1,1 do for dz=-1,1 do
                for _,door in ipairs(cells[(cx+dx)..","..(cz+dz)] or {}) do
                    local d=distance(door.position,p)
                    if d<=DOOR_NEAR and (not bd or d<bd) then best,bd=door,d end
                end
            end end
            if best then return best,walked end
        end
    end
    -- When the game finds no way to a point, the way through doors the character cannot open
    -- (GO Mods' idea, docs/ideas-from-go-mods.md 4): the first such door on it, how far, its
    -- name and whether it is locked once the party sees it (a door's state is not known out of
    -- sight), so "no route" becomes "a shut door, 20 m". Kept as routes are (h.keptRoute).
    function h.doorOnWay(from,to,entity,target,near)
        local now=h.time()
        local key=routeKey("door",to,target,near)
        h.doorRoutes=h.doorRoutes or {}
        local kept=h.doorRoutes[key]
        if kept and now<kept.due and distance(kept.from,from)<=ROUTE_MOVE and not (h.routesFreshUntil and now<h.routesFreshUntil) then
            return kept.door or nil
        end
        local route=h.path(from,to,entity,target,near,nil,true)
        if route and not route.reached and route.errorCause==1 then route=h.path(from,to,entity,target,near,LONG_HORIZON,true) end
        local door
        if route and route.reached then
            local found,along=h.firstDoorOn(route.nodes,from)
            if found then
                local seen=h.seen(found.id)
                local state=h.visible[found.id] and h.states and h.states[found.id]
                local name=seen and _G.Nav and _G.Nav.nameOf and soft(function() return _G.Nav.nameOf(found.entity) end) or nil
                door={id=found.id,position=copy(found.position),entity=found.entity,along=along,seen=seen or nil,
                    name=type(name)=="string" and name~="" and name or nil,
                    locked=type(state)=="table" and state.locked==true or nil,through=route.cost}
            end
        end
        h.diagnostic("route-door",{to=copy(to),found=route and route.reached==true or false,
            errorCause=route and route.errorCause,door=door and door.id,along=door and math.floor(door.along+0.5),
            ms=h.lastPath and h.lastPath.durationMs})
        h.doorRoutes[key]={door=door or false,from=copy(from),due=now+ROUTE_FOR}
        return door
    end
    -- A jump across a gap the game's routes cannot cross, toward a target it finds no way to
    -- (a11y-world-jumps; GO Mods' idea): the flood and the gap test on the AI grid, the landing
    -- checked with the game's route from it, the takeoff with its route from the character. The
    -- reach is the game's Jump (Projectile_Jump: TargetRadius 4.5 m, more with Strength; its
    -- preview decides at the edge), its ceiling TargetCeiling. Kept as routes are.
    local JUMP_BLOCK={WalkBlock=true,SlopeBlock=true,WalkBlockItem=true}
    local jumpStats
    function h.jumpToward(from,goal,entity,near)
        local J=_G.WorldJumps
        if not J or not from or not goal then return nil end
        local now=h.time()
        local key=routeKey("jump",goal,nil,near)
        h.jumpRoutes=h.jumpRoutes or {}
        local kept=h.jumpRoutes[key]
        if kept and now<kept.due and distance(kept.from,from)<=ROUTE_MOVE and not (h.routesFreshUntil and now<h.routesFreshUntil) then
            return kept.jump or nil
        end
        if jumpStats==nil then
            local stat=soft(function() return Ext.Stats.Get("Projectile_Jump") end)
            jumpStats={radius=tonumber(stat and soft(function() return stat.TargetRadius end)) or 4.5,
                ceiling=tonumber(stat and soft(function() return stat.TargetCeiling end)) or 0.8}
        end
        local heights,flags={},{}
        local grid={}
        function grid.heights(x,z)
            local k=string.format("%.1f,%.1f",x,z)
            if heights[k]==nil then heights[k]=soft(function() return h.heights(x,z) end) or false end
            return heights[k] or nil
        end
        function grid.blocked(x,y,z)
            local k=string.format("%.1f,%.1f,%.1f",x,y,z)
            if flags[k]==nil then
                local info=soft(function()
                    if api.SampleTile then return api.SampleTile({x,y,z}) end
                    return Ext.Level.GetTileDebugInfo({x,y,z})
                end)
                local blocked=false
                for _,f in ipairs(info and soft(function() return info.Flags end) or {}) do
                    if JUMP_BLOCK[tostring(f)] then blocked=true; break end
                end
                flags[k]=blocked
            end
            return flags[k]
        end
        local began=now
        local nav={}
        function nav.exhausted() return h.time()-began>0.6 end
        function nav.from(point,to)
            local r=h.path(point,to,entity,nil,near or 1,nil,nil,point)
            if r and not r.reached and r.errorCause==1 then r=h.path(point,to,entity,nil,near or 1,LONG_HORIZON,nil,point) end
            return r
        end
        function nav.to(point) return h.path(from,point,entity,nil,1) end
        local jump,candidates,tried=J.find(grid,nav,from,goal,
            {gapMax=math.max(4,math.min(8,math.floor(jumpStats.radius+1.5))),up=jumpStats.ceiling})
        h.diagnostic("route-jump",{to=copy(goal),candidates=candidates,tried=tried or (jump and jump.tried),
            gap=jump and jump.gap,takeoff=jump and jump.takeoff,landing=jump and jump.landing,ms=(h.time()-began)*1000})
        h.jumpRoutes[key]={jump=jump or false,from=copy(from),due=now+ROUTE_FOR}
        return jump
    end
    -- An entity's components, name and furniture mark are read once and kept: all its
    -- component names with a match on each, for every item every 0.4 s, were most of a scan
    -- (2026-12-07, the d-pad lag). What changes is still read fresh in record: place, health,
    -- death, the server's states. Kept facts go when the game creates or destroys one of
    -- WATCHED on the entity, on a new scene, a jump, a fight beginning or ending, a dialogue's
    -- end, for FRESH_AFTER_ACT seconds after the layer acts on it, before it is said
    -- (h.recheck), and after about FACTS_FOR seconds whatever happened. A change only the
    -- timeout found is logged: the events missed it.
    local FACTS_FOR,FRESH_AFTER_ACT=5,10
    local WATCHED={"Death","InventoryMember","ItemDestroyed","HasOpened","InteractionDisabled"}
    h.facts,h.freshUntil={},{}
    -- keepReach: the unexplored openings' verdicts stay (h.frontier), for a fight beginning.
    function h.forgetFacts(id,keepReach)
        if id then h.facts[id]=nil; return end
        h.facts={}; h.routes={}
        -- The characters' kept searches stay (h.frontierBy, h.frontierBorrowed), as the selected
        -- one's does: each is searched anew once stale, and a level change drops them all in
        -- h.frontier. Dropped here, a dialogue's or a fight's end left F2 an empty list for seconds.
        if not keepReach then h.forgetReach() end
    end
    -- Every character's verdicts go: a door that opens or the layer acting changes the ways of
    -- all. A search running on is ended by the new epoch; a character switch (h.reachableBy)
    -- swaps the tables and keeps the epoch, so a search goes on with its own character's table.
    function h.forgetReach()
        h.reachable={}; h.reachableBy={}; h.reachEpoch=(h.reachEpoch or 0)+1
    end
    -- The components record reads. Only a change in one of these, or in the name, is a miss
    -- worth logging: the first session logged 711, nearly all sound, outline, culling and
    -- one-frame components the engine turns over all the time (2026-12-07). How many other
    -- components changed is still counted in the record.
    local READ={}
    for _,name in ipairs({"eoc::inventory::MemberComponent","InventoryMember","ecl::Item","ClientItem","Health",
        "CanBeTargeted","eoc::item_template::CanMoveComponent","InteractionDisabled","eoc::item_template::DestroyedComponent",
        "UseAction","Ladder","IsDoor","Door","eoc::item::PortalComponent","ItemPortal","LevelTransition","Trap","CanInteract",
        "eoc::inventory::OwnerComponent","InventoryOwner","ecl::Character","ClientCharacter","HasOpened",
        "eoc::item::HasOpenedComponent","eoc::item::MapMarkerStyleComponent","MapMarkerStyle"}) do READ[name]=true end
    local function changed(old,new)
        local added,removed,others={},{},0
        for name in pairs(new.components) do
            if not old.components[name] then if READ[name] then added[#added+1]=name else others=others+1 end end
        end
        for name in pairs(old.components) do
            if not new.components[name] then if READ[name] then removed[#removed+1]=name else others=others+1 end end
        end
        if #added>0 or #removed>0 or old.name~=new.name then return added,removed,others end
    end
    -- An entity the game is still streaming in or out has no level component and often no
    -- name yet; 35 were kept half loaded and about 20 were nameless for up to FACTS_FOR
    -- seconds (2026-12-07). Such facts serve this scan only. How many were not kept is
    -- logged as a running total, at most every 10 seconds.
    local loading=0
    local function facts(entity,id)
        local now=h.time()
        local f=h.facts[id]
        if f and now<f.due and not (h.freshUntil[id] and now<h.freshUntil[id]) then return f end
        local fresh={components=_G.Nav.compSet(entity) or {},name=_G.Nav.nameOf(entity),at=now,
            due=now+FACTS_FOR*(0.8+0.4*math.random())}
        if f and now>=f.due and f.complete then
            local added,removed,others=changed(f,fresh)
            if added then
                h.diagnostic("facts-changed-unseen",{name=fresh.name,was=f.name,added=added,removed=removed,others=others,age=now-f.at})
            end
        end
        fresh.complete=fresh.name~=nil and (fresh.components["ls::LevelComponent"] or fresh.components.Level)~=nil
        if not fresh.complete then
            fresh.due=now; loading=loading+1
            if not h.loadingLogged or now-h.loadingLogged>=10 then
                h.loadingLogged=now; h.diagnostic("facts-loading",{notKept=loading,name=fresh.name})
            end
        end
        h.facts[id]=fresh
        return fresh
    end
    -- The events that drop an entity's kept facts. Which names the extender takes, and which
    -- events arrive on the client at all, is logged once each.
    do
        local ids,taken,refused={},{},{}
        local seen={}
        -- Of the watched events only an item destroyed (an obstacle, a door broken down) can
        -- open or close a way: it drops every kept route and the openings' verdicts. Any other
        -- drops the entity's own facts and the routes to it: dropping them all, each death in a
        -- fight would send every opening's route back to the game.
        local WAYS={ItemDestroyed=true}
        local function drop(event,name)
            return function(entity)
                local id=uuid(entity)
                if id then
                    h.facts[id]=nil
                    for key in pairs(h.routes) do if key:find("|"..id.."|",1,true) then h.routes[key]=nil end end
                end
                if WAYS[name] then h.routes={}; h.forgetReach() end
                if not seen[name..event] then
                    seen[name..event]=true
                    h.diagnostic("facts-event",{component=name,event=event,entity=id})
                end
            end
        end
        for _,name in ipairs(WATCHED) do
            local ok=false
            for _,event in ipairs({"OnCreate","OnDestroy"}) do
                local sub=soft(function() return Ext.Entity[event](name,drop(event,name)) end)
                if sub then ids[#ids+1]=sub; ok=true end
            end
            if ok then taken[#taken+1]=name else refused[#refused+1]=name end
        end
        if M.factWatch then for _,sub in ipairs(M.factWatch) do soft(function() Ext.Entity.Unsubscribe(sub) end) end end
        M.factWatch=ids
        h.diagnostic("facts-watch",{taken=taken,refused=refused})
    end
    -- Before an object is said, its facts are read anew; what the list held otherwise is logged.
    function h.recheck(item)
        if not item or not item.id or not h.facts[item.id] then return item end
        h.facts[item.id]=nil
        local fresh=h.resolve(item.id,h.actor)
        if not fresh then return item end
        if fresh.kind~=item.kind or fresh.name~=item.name or fresh.contents~=item.contents or fresh.downed~=item.downed then
            h.diagnostic("facts-stale-on-speech",{was={name=item.name,kind=item.kind,contents=item.contents,downed=item.downed},
                now={name=fresh.name,kind=fresh.kind,contents=fresh.contents,downed=fresh.downed}})
        end
        for _,key in ipairs({"name","kind","contents","health","downed","open","closed","locked","clutter","position","breakable",
            "lit","glow","effect","effects","switch","facing","statuses","concentration"}) do
            item[key]=fresh[key]
        end
        return item
    end
    -- What a sighted player sees on an object besides its name (docs/world-navigation.md,
    -- object state): lit, a glow or another visible effect, and which way it faces once the
    -- story has turned it.
    -- Lit is the BURNING status: torches, candles and braziers tie their flame and light to it
    -- (the BurningItem script's StatusDrivenLight, Status = "BURNING"), and the story lights
    -- and puts them out with it. Any other status with a visual (StatusEffect) shows on the
    -- object too: in its own name when the game shows that name (no DisablePortraitIndicator),
    -- else "glowing" for the light group and a neutral word for the rest. Surface statuses
    -- (wet, and the like) are left out: they come from the ground, not from the object.
    local function text(v)
        if type(v)=="table" or type(v)=="userdata" then
            local out={}; soft(function() for _,x in pairs(v) do out[#out+1]=tostring(x) end end)
            return table.concat(out,";")
        end
        return tostring(v or "")
    end
    -- A stats entry's name in the player's language (its DisplayName handle), or nil when it
    -- has none the game would show.
    local function statName(s)
        local handle=text(soft(function() return s.DisplayName end)):match("^([^;]+)")
        local name=handle and h.translate(handle,nil)
        if name==handle or name=="" or (type(name)=="string" and name:find("^h%x")) then return nil end
        return name
    end
    -- Whether the game keeps a status off the portraits and the target panel.
    local function offPortrait(s)
        return text(soft(function() return s.StatusPropertyFlags end)):find("DisablePortraitIndicator",1,true)~=nil
    end
    local statusLooks={}
    local function statusLook(status,object)
        local look=statusLooks[status]
        if look~=nil then return look end
        look=false
        if status=="BURNING" then look={lit=true}
        else
            local s=soft(function() return Ext.Stats.Get(status) end)
            local effect=s and soft(function() return s.StatusEffect end)
            local groups=s and text(soft(function() return s.StatusGroups end)) or ""
            if type(effect)=="string" and effect~="" and not groups:find("SG_Surface",1,true) then
                local name=not offPortrait(s) and statName(s) or nil
                look={glow=groups:find("SG_Light",1,true)~=nil,name=name}
                -- Most of them have only the game's placeholder for a name, "%%% EMPTY", said in
                -- German as "LEER": no name. It is told by the placeholder's own text in the
                -- player's language (one of its handles), never by our own words for it.
                local placeholder=h.translate("h03105996g97e4g4308gad08g8676288b9879",nil)
                if look.name and (look.name:find("%%%",1,true) or look.name==placeholder) then look.name=nil end
            end
        end
        statusLooks[status]=look
        -- Each status once, with the first object it was seen on: the test shows whether one
        -- of them sits on every object and would only be noise.
        h.diagnostic("object-status-look",{status=status,object=object,look=look})
        return look
    end
    h.facingLogged={}
    local function looks(entity,id,name,kind,state)
        local out={}
        local statuses=soft(function() return entity.StatusContainer.Statuses end)
        if statuses then
            local seen={}
            soft(function()
                for _,status in pairs(statuses) do
                    status=tostring(status)
                    local look=not seen[status] and statusLook(status,name)
                    seen[status]=true
                    if look and look.lit then out.lit=true
                    elseif look and look.name then out.effects=out.effects or {}; out.effects[#out.effects+1]=look.name
                    elseif look and look.glow then out.glow=true
                    elseif look then out.effect=true end
                end
            end)
        end
        if type(state)=="table" then
            out.switch=state.switch
            -- Facing only for an object the story has turned or moved (the server's
            -- TransformChanged): every chest has a facing, and saying it would be noise.
            if state.moved and kind=="objects" then
                local xyzw,wxyz
                if _G.Nav.yawOf then xyzw,wxyz=_G.Nav.yawOf(entity) end
                if type(xyzw)=="number" then
                    local names={"north","northeast","east","southeast","south","southwest","west","northwest"}
                    out.facing=names[math.floor(((xyzw*180/math.pi)%360+22.5)/45)%8+1]
                    if h.facingLogged[id]~=out.facing then
                        h.facingLogged[id]=out.facing
                        h.diagnostic("object-facing",{id=id,name=name,facing=out.facing,xyzw=xyzw,wxyz=wxyz})
                    end
                end
            end
        end
        return out
    end
    -- A creature's effects as the target panel shows them when it is hovered (TargetInfo.xaml:
    -- its StatusEffects, then ConcentrationSpell): each status with a name, unless the game
    -- keeps it off the portraits (DisablePortraitIndicator), and the spell it concentrates on.
    -- Burning, prone or concentrating was seen at a glance and not said at all (2026-12-10).
    local creatureStatuses={}
    local function creatureStatus(status)
        local name=creatureStatuses[status]
        if name~=nil then return name end
        local s=soft(function() return Ext.Stats.Get(status) end)
        name=s and not offPortrait(s) and statName(s) or false
        creatureStatuses[status]=name
        -- Each status once: the test shows whether one is said that the panel does not show.
        h.diagnostic("creature-status",{status=status,name=name})
        return name
    end
    local function creatureLooks(entity)
        local out={}
        local statuses=soft(function() return entity.StatusContainer.Statuses end)
        if statuses then
            local names,seen={},{}
            soft(function()
                for _,status in pairs(statuses) do
                    local name=creatureStatus(tostring(status))
                    if name and not seen[name] then seen[name]=true; names[#names+1]=name end
                end
            end)
            -- The container is a map; sorted, the same effects are said in the same order.
            table.sort(names)
            if #names>0 then out.statuses=names end
        end
        local spell=soft(function() return entity.Concentration.SpellId.OriginatorPrototype end)
        local s=type(spell)=="string" and spell~="" and soft(function() return Ext.Stats.Get(spell) end)
        out.concentration=s and statName(s) or nil
        return out
    end
    local function record(entity,id,kind)
        local position=_G.Nav.positionOf(entity)
        if not position then return nil end
        local kept=facts(entity,id)
        local components=kept.components
        if components["eoc::inventory::MemberComponent"] and component(entity,"InventoryMember")
            and soft(function() return entity.InventoryMember.Inventory end)~=nil then return nil end
        if kind=="visible" then
            -- A sighted player can only act on an item the game lets them hover and use:
            -- one with a use action, one they can move or pick up, a container, door,
            -- ladder or exit. Wall growths, set dressing and an item's destroyed husk
            -- (Nautiloid, 2026-11-20: salt tubers 5-12 m up the walls, an unnamed object
            -- on the player, the exploded brine pool) offer nothing, so they are not listed.
            local isItem=components["ecl::Item"] or components.ClientItem
            -- An item the game lets an attack target and that has health is breakable (live
            -- 2026-11-30: the weak bottom of a cage, 5 of 5, the only way to free its captive):
            -- a sighted player sees its name and health bar on hover.
            -- Only a fixed one: a bottle or pot one can pick up stays an item.
            local breakable=isItem and components.Health and components.CanBeTargeted
                and not components["eoc::item_template::CanMoveComponent"]
                and (soft(function() return entity.Health.Hp end) or 0)>0
            if isItem and (components.InteractionDisabled or components["eoc::item_template::DestroyedComponent"]
                or not (breakable or components.UseAction or components["eoc::item_template::CanMoveComponent"] or components.Ladder
                    or components.IsDoor or components.Door or components["eoc::item::PortalComponent"] or components.ItemPortal
                    or components.LevelTransition or components.Trap or components.CanInteract
                    or components["eoc::inventory::OwnerComponent"] or components.InventoryOwner)) then
                return nil
            end
            if components.IsDoor or components.Door then kind="doors"
            elseif components["eoc::item::PortalComponent"] or components.ItemPortal or components.LevelTransition
                or components.Ladder then kind="exits"
            elseif components.Trap then kind="traps"
            -- A character before an inventory: a body has one too, and read as a container it
            -- waited for HasOpened, which a body never gets (live 2026-12-03: the fisher on the
            -- beach, looted and empty, came back "container, not searched" once out of sight).
            elseif components["ecl::Character"] or components.ClientCharacter then
                kind=component(entity,"Death") and "corpses" or "neutrals"
            elseif components["eoc::inventory::OwnerComponent"] or components.InventoryOwner then kind="containers"
            elseif components.CanInteract or components.UseAction or breakable then kind="objects"
            elseif components["ecl::Item"] or components.ClientItem then kind="items"
            else return nil end
        end
        local name=kept.name or h.translate("World" .. kind, kind)
        -- Furniture and tableware have their own subcategories (a11y-world, hideFurnishings).
        if (kind=="objects" or kind=="items") and kept.clutter==nil then kept.clutter=M.clutter(entity) or false end
        local clutter=(kind=="objects" or kind=="items") and kept.clutter or nil
        -- A body has no hit points to tell: every one read so far said 0 (368 times in the logs
        -- up to 2026-12-06), and is it a body is said by its kind. A character at 0 who is not
        -- dead is down, dying (DOWNED) or knocked out, said in the game's own word for it, and
        -- its 0 not at all: Gale lay down from round five to the end of a fight heard only as
        -- "0 of 14 health", as a body is (2026-12-05).
        local health=component(entity,"Health")
        local character=components["ecl::Character"] or components.ClientCharacter
        local downed=character and kind~="corpses" and not component(entity,"Death") and health
            and soft(function() return health.Hp<=0 end)==true or nil
        if kind=="corpses" or downed then health=nil end
        local state=h.states and h.states[id]
        -- The game's own container marks (WorldTooltips.xaml, ContainerState): "Empty" once
        -- opened with nothing left, "*" while never opened. Opened and still holding loot is
        -- unmarked. Contents are only trusted once opened: an unopened container may not have
        -- replicated them to the client yet.
        local contents
        if kind=="corpses" and not (components["eoc::inventory::OwnerComponent"] or components.InventoryOwner) then
            -- A body with no inventory has nothing to search (live 2026-11-27: the dead
            -- mind flayer on the Nautiloid). The game draws no mark on it, neither "*" nor
            -- "Empty"; the scanner treats it as finished.
            contents="none"
        elseif kind=="corpses" then
            -- A body never gets HasOpened; the game marks an opened body in its Loot flags
            -- (Nav.lootOpened). Its weapons sit in a second inventory, so all are counted.
            if components.HasOpened or (_G.Nav.lootOpened and _G.Nav.lootOpened(entity)) then
                local read=_G.Nav.bodyContentsOf or _G.Nav.contentsOf
                local items=read and soft(function() return read(entity) end)
                if type(items)=="table" and #items==0 then contents="empty" end
            else
                contents="unsearched"
            end
        elseif kind=="containers" then
            if components.HasOpened or components["eoc::item::HasOpenedComponent"] then
                local items=_G.Nav.contentsOf and soft(function() return _G.Nav.contentsOf(entity) end)
                if type(items)=="table" and #items==0 then contents="empty" end
            else
                contents="unsearched"
            end
        end
        local look=not character and looks(entity,id,name,kind,state) or {}
        local creature=character and kind~="corpses" and creatureLooks(entity) or {}
        return {id=id,entity=entity,position=position,name=name,kind=kind,visible=true,
            lit=look.lit,glow=look.glow,effect=look.effect,effects=look.effects,switch=look.switch,facing=look.facing,
            statuses=creature.statuses,concentration=creature.concentration,
            open=type(state)=="table" and state.open or nil,
            closed=type(state)=="table" and state.open==false or nil,
            locked=type(state)=="table" and state.locked==true or nil,contents=contents,
            story=type(state)=="table" and state.story==true or nil,
            storyInside=type(state)=="table" and state.storyInside==true or nil,
            clutter=clutter,
            -- One of the player's own party (the client's PartyMember, as partyHolds reads it),
            -- not any ally: the player knows the party by name, an allied stranger they do not.
            party=kind=="allies" and component(entity,"PartyMember")~=nil or nil,
            poi=components["eoc::item::MapMarkerStyleComponent"]==true or components.MapMarkerStyle==true,
            breakable=kind=="objects" and components.Health and components.CanBeTargeted
                and not (components.UseAction or components.CanInteract or components["eoc::item_template::CanMoveComponent"]) or nil,
            downed=downed,
            health=health and soft(function() return h.format("PositionOf", "%s of %s", health.Hp, health.MaxHp) end)}
    end
    -- The game's own target (the pad's d-pad cycle), made a scanner item when the scanner does
    -- not hold it. The scanner lists what the acting character sees; the game offers whatever
    -- the party sees, as a sighted player sees it, so far enemies were said by name alone, with
    -- no place, health or preview (2026-12-04). Its side comes from the fight (a11y-combat-host).
    -- The side of a character the server has not sided this scan: record alone calls every
    -- living character neutral, so an enemy out of the scanner's sight would be walked toward
    -- rather than attacked. The side comes from the fight (a11y-combat-host).
    local function sided(entity,kind)
        if kind~="neutrals" then return kind end
        local combat=_G.WorldUI and _G.WorldUI.combatHost
        local side=combat and combat.relation and soft(function() return combat.relation(entity) end)
        return side or kind
    end
    function h.targetItem(entity)
        local id=entity and uuid(entity)
        if not id then return nil end
        local kind=h.visible[id]
        if not kind then
            local seen=record(entity,id,"visible")
            if not seen then return nil end
            kind=sided(entity,seen.kind)
            if kind==seen.kind then return seen end
        end
        return record(entity,id,kind)
    end
    function h.resolve(id,actor)
        local marker=h.markers[id]
        -- A quest marker is where the game's map points; it needs no sight or ground under it.
        -- Nor does an unexplored place or its door: the walk goes to the walkable ground the
        -- game routes to nearest it (h.reach).
        if marker and (marker.questMarker or marker.remembered or marker.mark or marker.portal or marker.placeRow) then
            return actor and actor.context==h.scene and marker or nil
        end
        if marker and (marker.kind=="unexplored" or marker.roomExit) then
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
    -- A complete game route to within 1.5 m of a point (no diagnostics, for background checks).
    function h.reaches(entity,point)
        local path=entity and Ext.Level.BeginPathfindingImmediate(entity,point)
        if not path then return false end
        local ok,reached=pcall(function()
            path.CanUseLadders=true; path.CloseEnoughMin=0; path.CloseEnoughMax=1.5
            return Ext.Level.FindPath(path)==true and path.DestinationReached==true
        end)
        Ext.Level.ReleasePath(path)
        return ok and reached==true
    end
    -- The change-only wall radar (a11y-world-radar) at a point: the AI grid's floor heights
    -- and tile flags, answered for a second, and the game's pathfinder for its simulated walk,
    -- started at the walk's own point. One poll spends at most 12 ms of routes after its first
    -- walk, and no route searches further than 500 (Mazzle_Lib's horizon for distance checks;
    -- a route to a goal it could not reach searched up to 20 ms). SearchHorizon is a field of
    -- the extender's AiPath and counts the 0.5 m search tiles opened, not metres (the game's
    -- search, bg3_dx11.exe 0x140e3f440); spent, the search fails with ErrorCause 1. The game's
    -- default is 32000 (0x141bcc961, and the extender's reset), and the game itself asks some
    -- searches for 1600 or 5000. 500 is our own measure: in the logs to 2026-12-10 a spent
    -- 32000 cost 19 to 46 ms, a radar hop needs a few metres, and 500 stays under 1 ms.
    local RADAR_SLOW_MS=25
    function h.radar(point,facing)
        local R=_G.WorldRadar
        if not R or not h.actor then return nil end
        local now=h.time()
        local s=h.radarState
        local climb=h.actor.climbHeight or 2.1
        if not s or s.scene~=h.scene or s.actor~=h.actor.id or s.climb~=climb then
            s={scene=h.scene,actor=h.actor.id,climb=climb,heights={},flags={},sweptAt=now,
                radar=R.new({climbHeight=climb,fallHeight=h.extraData("FallDamageMinimumDistance",4)})}
            h.radarState=s
        end
        local cell=s.radar.config.cell
        local function tile(v) return R.tileCentre(v,cell) end
        local grid={}
        function grid.heights(x,z)
            local key=tile(x)..","..tile(z); local c=s.heights[key]
            if not c or now-c.at>1 then c={at=now,value=soft(function() return Ext.Level.GetHeightsAt(tile(x),tile(z)) end)}; s.heights[key]=c end
            return c.value
        end
        function grid.flags(x,y,z)
            local key=tile(x)..","..tile(z)..","..string.format("%.1f",y); local c=s.flags[key]
            if not c or now-c.at>1 then
                -- The fork's SampleTile answers for this tile alone, or nil. An older extender has only
                -- the debug read, which writes every answer into one shared record and returns it
                -- unchanged on a miss (SE Lua/Libs/Level.inl, gTestTile). The radar asks only at a
                -- height GetHeightsAt just gave for this column, over the same tiles, so a miss is
                -- next to impossible; but should one come, the record still names the tile of the
                -- last column asked, and that is refused. Either way a tile far from the asked
                -- height is another floor's, not this one.
                local column=tile(x)..","..tile(z)
                local info=soft(function()
                    if api.SampleTile then return api.SampleTile({tile(x),y,tile(z)}) end
                    local record=Ext.Level.GetTileDebugInfo({tile(x),y,tile(z)})
                    local id=record and record.SubgridId~=nil
                        and (tostring(record.SubgridId)..":"..tostring(record.TileX)..":"..tostring(record.TileY))
                    if id then
                        local stale=id==s.debugTile and column~=s.debugColumn
                        s.debugTile,s.debugColumn=id,column
                        if stale then return nil end
                    end
                    return record
                end)
                local value
                if info and math.abs((soft(function() return info.MaxHeight end) or y)-y)<1 then
                    value={}
                    for _,flag in ipairs(soft(function() return info.Flags end) or {}) do value[tostring(flag)]=true end
                    if hazardous[tostring(soft(function() return info.GroundSurface end))]
                        or hazardous[tostring(soft(function() return info.CloudSurface end))] then value.Danger=true end
                end
                c={at=now,value=value}; s.flags[key]=c
            end
            return c.value
        end
        function grid.explored(x,z) return h.fogAt({x,0,z}) end
        local began=now
        local nav={routes=0}
        function nav.exhausted() return h.time()-began>0.012 end
        function nav.path(from,to)
            nav.routes=nav.routes+1
            local path=Ext.Level.BeginPathfindingImmediate(h.actor.entity,to)
            if not path then return nil end
            local ok,nodes=pcall(function()
                path.SearchHorizon=500; path.CloseEnoughMin=0; path.CloseEnoughMax=0.25
                -- The game's search starts from SourceAdjusted, a field of the extender's AiPath
                -- (bg3_dx11.exe 0x140e3eaed reads it at the search's start); SourceOriginal only
                -- records where the character stood. Our path probe of 2026-11-30 heard it: the
                -- route starts where it is set.
                path.SourceOriginal=from; path.SourceAdjusted=from
                if Ext.Level.FindPath(path)~=true or path.DestinationReached~=true then return nil end
                local out={}; for _,node in ipairs(path.Nodes) do out[#out+1]=copy(node.Position) end
                return out
            end)
            Ext.Level.ReleasePath(path)
            return ok and nodes or nil
        end
        local events=s.radar.poll(grid,nav,point,facing,now)
        -- What the radar decided, heard or not: a cue, a silent first reading, an opening held
        -- back, and a start-over with its reason. A poll that changed nothing writes nothing.
        local reset=s.radar.lastReset; s.radar.lastReset=nil
        if #events>0 or reset then
            local parts={}
            if reset then parts[1]=string.format("start over (%s %.1f)",reset.why,reset.by) end
            for _,e in ipairs(events) do
                local r=e.reading
                parts[#parts+1]=string.format("%s %s%s%s",e.dir or "?",e.kind,e.why and " ("..e.why..")" or e.unexplored and " (unexplored)" or "",
                    r and string.format(" %.1f m%s",r.reach,r.stop and " "..r.stop or "") or "")
            end
            h.radarLog(string.format("poll at %.1f,%.1f,%.1f facing %.0f: %s",point[1],point[2],point[3],facing,table.concat(parts,"; ")))
        end
        if now-s.sweptAt>5 then
            for _,cache in ipairs({s.heights,s.flags}) do for key,c in pairs(cache) do if now-c.at>5 then cache[key]=nil end end end
            s.sweptAt=now
        end
        -- The readings are described only when the status is read, not on every poll. A poll that
        -- runs long is reported, at most every five seconds, with what it spent.
        local ms=(h.time()-began)*1000
        s.lastPoll={at=now,ms=ms,routes=nav.routes}
        if ms>RADAR_SLOW_MS and now-(s.slowAt or -math.huge)>5 then
            s.slowAt=now
            h.diagnostic("radar-slow-poll",{ms=ms,routes=nav.routes})
        end
        return events
    end
    function h.radarReset() if h.radarState then h.radarState.radar.reset() end end
    -- The radar's own log: short lines, written together once a second by the layer's log
    -- (a11y-log, channel radar), so a walk costs no JSON and no write per line (a diagnostic
    -- record cost 5 to 8 ms on 2026-12-07). The log says a slow write itself.
    function h.radarLog(line)
        local log=h.logChannel("radar")
        if log then log.line(line) else soft(function() Ext.Utils.Print(string.format("[radar] %.2f %s",h.time(),line)) end) end
    end
    -- The left stick, -1..1 each way (x right, y as the pad reports it), or nil off the pad.
    function h.stick()
        local pad=_G.Pad
        local v=pad and pad.leftStickValue
        if not v or not (v.LeftX or v.LeftY) then return nil end
        return v.LeftX or 0,v.LeftY or 0,pad.leftStickPushed and pad.leftStickPushed()==true
    end
    -- The radar stops asking once the cursor rests (a11y-world-audio). A flip not yet confirmed
    -- or a walk the time budget left out at that moment would go unheard: logged, to learn
    -- whether the rest it waits for is long enough.
    function h.radarRest()
        local S=h.radarState and h.radarState.radar.state
        if not S then return end
        local waiting=#(S.carry or {})
        for i=1,4 do if S[i] and S[i].cand then waiting=waiting+1 end end
        if waiting>0 then h.diagnostic("radar-rest-waiting",{waiting=waiting,radar=h.radarState.radar.describe()}) end
    end
    -- The game's explored layer (about 20 KB per read on the Nautiloid, 160 KB on WLD_Main_A).
    -- It was re-read twice a second, and on WLD_Main_A each first read after that half second
    -- cost 70 to 80 ms, whoever asked (2026-12-08: 2165 slow ticks of the room part outside any
    -- build, and the same cost in a scan's remembered, hazards or unexplored part when a scan
    -- asked first), some 160 s of a 40-minute session. Only the party exploring changes it, so
    -- it is re-read every SHROUD_EVERY seconds once the character has moved SHROUD_MOVED metres
    -- since the last read (or with no character to tell), and every SHROUD_IDLE seconds whatever
    -- happens (a companion off exploring, a story reveal). What reads it can wait that long: rooms
    -- rebuild 5 s apart at most and the unexplored openings 3 s apart. A read of 5 ms or more is
    -- logged.
    local SHROUD_EVERY,SHROUD_MOVED,SHROUD_IDLE=2,1,10
    function h.shroud()
        local now=h.time()
        local cache=h.shroudCache
        local here=h.actor and h.actor.position
        if cache and cache.level==h.level and now-cache.at<SHROUD_IDLE and (now-cache.at<SHROUD_EVERY
            or here and cache.from and distance(here,cache.from)<SHROUD_MOVED) then
            return cache.shroud,cache.reason
        end
        local shroud,reason
        local started=h.clock()
        if api.GetShroud then
            local ok,value,why=pcall(api.GetShroud)
            if ok then shroud,reason=value,why else reason=tostring(value) end
        else reason="no shroud reader" end
        local ms=h.clock()-started
        if ms>=5 then h.timing(string.format("shroud read %.1f ms, %d cells",ms,shroud and #shroud.Cells or 0)) end
        h.shroudCache={at=now,level=h.level,from=copy(here),shroud=shroud,reason=reason}
        return shroud,reason
    end
    -- Explored on the game's map at a position: true/false, nil without fog data.
    function h.fogAt(point)
        local shroud=h.shroud()
        return shroud and _G.WorldFrontier and _G.WorldFrontier.explored(shroud,point[1],point[3])
    end
    -- Openings cover the whole level; the costly search runs at most every 3 s and only
    -- when the explored area changed. Placing them relative to the cursor is cheap.
    function h.frontier(center,range,actor)
        local now=h.time()
        local openings={}
        local shroud,reason=h.shroud()
        if shroud and _G.WorldFrontier then
            -- A search's openings are those its character can walk to: kept per character, as the
            -- verdicts are (h.reachableBy), and given back when that character is chosen again.
            local who=actor and actor.id or ""
            h.frontierWho=who
            local cache=h.frontierCache
            if cache and cache.scene~=h.level then cache=nil; h.frontierCache=nil; h.frontierBy={}; h.frontierBorrowed=nil end
            -- Looked up whenever the kept search is not this character's, none kept included: F1,
            -- F2, F1 before the second search ends gives the first its own back, not a new search.
            if not cache or cache.actor~=who then
                h.frontierBy=h.frontierBy or {}
                if cache then
                    h.frontierBy[cache.actor or ""]=cache
                    -- Until the new character's own search ends, the one before it is shown: a party
                    -- stands together, and an empty list for seconds would read as places gone.
                    h.frontierBorrowed=cache
                end
                cache=h.frontierBy[who]
                if cache and cache.scene~=h.level then cache=nil end
                h.frontierCache=cache
            end
            if cache then h.frontierBorrowed=nil end
            local borrowed=h.frontierBorrowed
            if borrowed and borrowed.scene~=h.level then borrowed=nil; h.frontierBorrowed=nil end
            local running=h.jobRunning("openings")
            if running and (running.scene~=h.level or running.actor~=who) then running=nil end
            -- The search runs as background work (h.startJob), within the frame budget it shares
            -- with the room build; the scan places the last finished search's openings meanwhile.
            -- Run in the scan's own frame it asked every opening's route at once: 39 routes held
            -- the game 0.85 to 0.92 s each time the kept answers had run out (2026-12-10).
            if not running and (not cache or (now-cache.at>=3 and cache.cells~=shroud.Cells)) then
                local began,scene,cells,height=now,h.level,shroud.Cells,center[2]
                _G.WorldFrontier.pace=h.pace
                -- Taken now, not at the job's first step: a switch before that step would give
                -- the search the next character's table.
                h.reachable=h.reachable or {}
                local known,epoch=h.reachable,h.reachEpoch
                h.startJob("openings",function()
                -- The verdicts belong to the table of them the search began with, its character's
                -- (a switch swaps h.reachable and the search goes on with its own). When the kept
                -- facts are forgotten meanwhile (a scene change, a game event, the layer acting:
                -- h.forgetReach) the search ends at its next step and its result is dropped: run on, it would
                -- write answers asked before the clear into the new table, and after a level
                -- change the old level's under fog cell keys the new level's openings share.
                local cache={at=began,scene=scene,actor=who,cells=cells,openings=_G.WorldFrontier.openings(shroud,function(point)
                    local p=api.SampleSurface(point); return p and copy(p) or nil
                end,height)}
                if h.reachEpoch~=epoch then return nil end
                -- Fog the party cannot walk into (ground seen far below a deck, a sealed
                -- area) is no lead: keep the openings the game can find a path to.
                -- Whether the party reaches an opening is kept per fog cell of it: one way within
                -- the level stays a way as the party walks, and asking every opening again on
                -- every new patch of fog was 67 to 250 ms a time, most of the fog part of a scan
                -- (2026-12-07). Kept by the opening's first cell, it was asked again 6256 times
                -- and kept 1547 in a day's walking (2026-12-07): the first cell moves as the fog
                -- recedes, the rest of the opening stays. An opening any of whose cells has a
                -- verdict takes it. Kept until a scene change, a jump, a fight ending (not its
                -- beginning), a game event that can open or close a way, or the layer acting
                -- (h.forgetFacts), and REACH_FOR seconds at most.
                local REACH_FOR=30
                local reachable,asked,kept={},0,0
                for _,opening in ipairs(cache.openings) do
                    local target=actor and _G.WorldFrontier.place({opening},actor.position,math.huge)[1]
                    local ok=not actor
                    if target then
                        local keys=opening.keys or {opening.id}
                        local verdict
                        for _,key in ipairs(keys) do
                            local v=known[key]
                            if v and h.time()<v.due then verdict=v; break end
                        end
                        if verdict then kept=kept+1
                        else asked=asked+1; verdict={yes=h.reaches(actor.entity,target.position),due=h.time()+REACH_FOR} end
                        for _,key in ipairs(keys) do known[key]=verdict end
                        ok=verdict.yes
                    end
                    if ok then reachable[#reachable+1]=opening end
                    -- One route a step: the frame goes back once the shared slice is spent, only
                    -- once the verdict is written, so no clear falls between asking and writing.
                    h.pace()
                    if h.reachEpoch~=epoch then return nil end
                end
                cache.found=#cache.openings; cache.openings=reachable; cache.asked=asked; cache.kept=kept
                cache.ms=(h.time()-began)*1000
                return cache
                end,function(result,err,work)
                    if err then
                        -- A failed search is not retried at once: it waits as a finished one would.
                        local failed={at=began,scene=scene,actor=who,cells=cells,openings={},found=0,error=err}
                        if who==h.frontierWho then h.frontierCache=failed end
                        h.diagnostic("frontier",{error=err}); return
                    end
                    if result and result.scene==h.level then
                        result.slices=work and work.slices
                        if who==h.frontierWho then h.frontierCache=result
                        else h.frontierBy=h.frontierBy or {}; h.frontierBy[who]=result end
                    end
                end)
                local job=h.jobRunning("openings"); job.scene=scene; job.actor=who
            end
            local shown=cache or borrowed
            if shown then openings=_G.WorldFrontier.place(shown.openings,center,range) end
        end
        -- Where the party stands on the shroud grid, for checking its coordinates live.
        local probe={reason=reason,openings=#openings,found=h.frontierCache and h.frontierCache.found,searchMs=h.frontierCache and h.frontierCache.ms,
            routesAsked=h.frontierCache and h.frontierCache.asked,routesKept=h.frontierCache and h.frontierCache.kept,
            searchSlices=h.frontierCache and h.frontierCache.slices,
            nearest=openings[1] and {position=copy(openings[1].position),distance=openings[1].distance,cells=openings[1].cells}}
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
        return openings
    end
    -- Background work: every long job of the map (the room build, the search for which unexplored
    -- openings the party can reach) runs as a coroutine, and all of them share one budget a
    -- frame, WORK_BUDGET ms, taken in turn so none starves the others. Each job had sliced its
    -- own way, or not at all: the opening search asked 39 routes in one frame, 0.9 s (2026-12-10),
    -- and two jobs with their own slices could stack in a frame. A job paces with h.pace(), which
    -- hands the frame back once the shared slice is spent; a single game call (one route) is never
    -- cut, so a frame may run over by one call. h.startJob(name, fn, done) starts a job, replacing
    -- one of that name; done(result, error) runs when it ends.
    local WORK_BUDGET=4
    h.jobs={}
    local jobTurn=0
    -- A job whose steps are each a costly game call paces here at every step; the room module,
    -- whose steps are light, weighs them and asks this pace every 200 (WorldRooms.yield).
    function h.pace()
        if coroutine.isyieldable() and h.workEnds and h.clock()>=h.workEnds then coroutine.yield() end
    end
    function h.startJob(name,fn,done)
        for i=#h.jobs,1,-1 do if h.jobs[i].name==name then table.remove(h.jobs,i) end end
        h.jobs[#h.jobs+1]={name=name,co=coroutine.create(fn),done=done,began=h.time(),slices=0}
    end
    function h.jobRunning(name)
        for _,job in ipairs(h.jobs) do if job.name==name then return job end end
    end
    -- A frame that ran over (one route is 25 to 45 ms, and is never cut) is paid back: the work
    -- rests until the overrun, spread at WORK_BUDGET ms over frames of WORK_FRAME ms, is back
    -- within the budget. Without it the unexplored search ran 30 ms in nearly every frame for
    -- seconds (live 2026-12-13: 100 to 600 ms of each second in the world tick, frames of 150 ms).
    -- The rest is at most WORK_REST_MAX ms: one call held by a busy interface (825 ms, live) would
    -- otherwise stop the room build and the unexplored search for seconds.
    local WORK_FRAME,WORK_REST_MAX=16,500
    function h.advanceJobs()
        if #h.jobs==0 then h.workRestUntil=nil; return end
        local start=h.clock()
        if h.workRestUntil and start<h.workRestUntil then return end
        local R=_G.WorldRooms
        local ends=start+WORK_BUDGET
        h.workEnds=ends
        if R then R.yield=h.pace end
        -- Each frame begins with the next job in turn, then the others while the budget lasts.
        jobTurn=jobTurn%#h.jobs+1
        local order={}
        for k=0,#h.jobs-1 do order[#order+1]=h.jobs[(jobTurn-1+k)%#h.jobs+1] end
        for _,job in ipairs(order) do
            if h.clock()>=ends then break end
            job.slices=job.slices+1
            local ok,result=coroutine.resume(job.co)
            local dead=not ok or coroutine.status(job.co)=="dead"
            if dead then
                for i=#h.jobs,1,-1 do if h.jobs[i]==job then table.remove(h.jobs,i) end end
                if job.done then
                    local fine,err=pcall(job.done,ok and result or nil,not ok and tostring(result) or nil,job)
                    if not fine then h.diagnostic("job-error",{job=job.name,error=tostring(err)}) end
                end
            end
        end
        local over=h.clock()-start-WORK_BUDGET
        h.workRestUntil=over>0 and h.clock()+math.min(over/WORK_BUDGET*WORK_FRAME,WORK_REST_MAX) or nil
    end
    -- Rooms (a11y-world-rooms) over the explored part of the level: the game's AI grid is
    -- sampled into a 0.5 m raster spanning the explored area of the fog grid, segmented in
    -- a coroutine a few milliseconds per frame, and rebuilt when the explored area grows.
    -- One walkable layer at the party's height: a deck far above or below is not part of it.
    local ROOM_CELL,ROOM_LAYER,ROOM_MAX=0.5,8,520
    local function roomClass(room,stair)
        if stair then return "stairs" end
        if room.elong>2.6 and room.meanClear<2.2 then return "passage" end
        if room.elong>3.2 then return "corridor" end
        if room.area<35 then return "small" end
        if room.area>220 then return "hall" end
        return "room"
    end
    local function buildRooms(shroud,refY,step,anchor)
        local R=_G.WorldRooms
        local w0,size=shroud.Width,0.5/shroud.Scale
        local minC,minR,maxC,maxR
        for i=1,#shroud.Cells do
            if shroud.Cells:byte(i)>=128 then
                local c,r=(i-1)%w0,(i-1)//w0
                minC=math.min(minC or c,c); maxC=math.max(maxC or c,c)
                minR=math.min(minR or r,r); maxR=math.max(maxR or r,r)
            end
            if i%20000==0 then R.pace(20000) end
        end
        if not minC then return nil end
        local x0=shroud.MinX*0.5+minC*size-size; local z0=shroud.MinZ*0.5+minR*size-size
        local w=math.ceil(((maxC-minC+3)*size)/ROOM_CELL); local d=math.ceil(((maxR-minR+3)*size)/ROOM_CELL)
        -- A very large explored area keeps the window around the party.
        if w>ROOM_MAX then x0=math.max(x0,anchor[1]-ROOM_MAX*ROOM_CELL/2); w=ROOM_MAX end
        if d>ROOM_MAX then z0=math.max(z0,anchor[3]-ROOM_MAX*ROOM_CELL/2); d=ROOM_MAX end
        local walk,y,conn={}, {}, {}
        for gz=0,d-1 do
            for gx=0,w-1 do
                local i=gz*w+gx
                local p=api.SampleSurface({x0+(gx+0.5)*ROOM_CELL,refY,z0+(gz+0.5)*ROOM_CELL})
                walk[i]=p~=nil and math.abs(p[2]-refY)<=ROOM_LAYER; y[i]=walk[i] and p[2] or refY
                -- A ground sample is the build's dearest step (about 7 microseconds).
                R.pace(20)
            end
        end
        local climb=step+0.15
        for i=0,w*d-1 do
            local bits=0
            if walk[i] then
                local gz,gx=i//w,i%w
                for k=1,8 do
                    local nz,nx=gz+R.DZ[k],gx+R.DX[k]
                    local j=nz*w+nx
                    if nz>=0 and nx>=0 and nz<d and nx<w and walk[j] and math.abs(y[i]-y[j])<=climb
                        and (k<=4 or walk[gz*w+nx] and walk[nz*w+gx]) then bits=bits|(1<<(k-1)) end
                end
            end
            conn[i]=bits
            if i%w==0 then R.pace(w) end
        end
        local res=R.segment(walk,y,conn,w,d,ROOM_CELL)
        -- Room records: centroid, area, mean clearance and elongation, numbered south to
        -- north then west to east.
        local stats={}
        for i=0,w*d-1 do
            local l=res.label[i]
            if l>=0 then
                local s=stats[l] or {n=0,sx=0,sy=0,sz=0,gx=0,gz=0,xx=0,zz=0,xz=0,clear=0,cells={}}
                stats[l]=s
                local gx,gz=i%w,i//w
                s.n=s.n+1; s.sx=s.sx+x0+(gx+0.5)*ROOM_CELL; s.sy=s.sy+y[i]; s.sz=s.sz+z0+(gz+0.5)*ROOM_CELL
                s.gx=s.gx+gx; s.gz=s.gz+gz; s.xx=s.xx+gx*gx; s.zz=s.zz+gz*gz; s.xz=s.xz+gx*gz
                s.clear=s.clear+math.min(res.clear[i],20); s.cells[#s.cells+1]=i
            end
            if i%w==0 then R.pace(w) end
        end
        local list={}
        for l,s in pairs(stats) do
            local mx,mz=s.gx/s.n,s.gz/s.n
            local cxx,czz,cxz=s.xx/s.n-mx*mx,s.zz/s.n-mz*mz,s.xz/s.n-mx*mz
            local tr,det=cxx+czz,cxx*czz-cxz*cxz
            local disc=math.sqrt(math.max(0,tr*tr/4-det))
            local e1,e2=tr/2+disc,math.max(tr/2-disc,1e-6)
            local room={label=l,cells=s.cells,area=s.n*ROOM_CELL*ROOM_CELL,meanClear=s.clear/s.n,elong=math.sqrt(e1/e2),
                centroid={s.sx/s.n,s.sy/s.n,s.sz/s.n}}
            room.class=roomClass(room,res.stairs[l])
            list[#list+1]=room
        end
        table.sort(list,function(a,b)
            if math.abs(a.centroid[3]-b.centroid[3])>0.01 then return a.centroid[3]<b.centroid[3] end
            return a.centroid[1]<b.centroid[1]
        end)
        local rooms={}
        for index,room in ipairs(list) do room.id=index; rooms[room.label]=room end
        return {x0=x0,z0=z0,w=w,d=d,cell=ROOM_CELL,y=y,res=res,rooms=rooms,list=list,count=#list,refY=refY}
    end
    local function roomLevel() return h.scene and h.scene:match("^(.-)/") or h.scene or "level" end
    local function roomCell(map,point)
        if not map or not map.w then return nil end
        local gx=math.floor((point[1]-map.x0)/map.cell); local gz=math.floor((point[3]-map.z0)/map.cell)
        if gx<0 or gz<0 or gx>=map.w or gz>=map.d then return nil end
        return gz*map.w+gx,gx,gz
    end
    -- Whether a room map holds the floor the character stands on. The map is one walkable layer,
    -- ROOM_LAYER either side of the height it was built at, sampled at that height. It was
    -- rebuilt whenever the character stood 4 m off that height, at once and however new the map:
    -- in a fight on the spider ledges and webs (2026-12-08) every climb and drop between two
    -- heights started a full build that knew nothing the last one had not. Now a character
    -- beyond the layer, where no room can be found, still rebuilds at once; one inside it rebuilds
    -- only when the ground the map sampled under its feet is another floor (more than 2 m off),
    -- and no sooner than the map is 5 s old, as for the explored area. Coming back to a height the
    -- map already sampled builds nothing.
    -- A spot outside the map's window, or one the map holds no floor for (a web, a blocked
    -- tile), says nothing about another floor: those wait for the explored area to change.
    local function sampledFloor(map,p)
        local i=roomCell(map,p)
        return i==nil or map.res.label[i]<0 or math.abs(map.y[i]-p[2])<=2
    end
    -- Starts the room build when the map is stale; the build itself runs as background work
    -- (h.advanceJobs), within the frame budget it shares with the other jobs.
    function h.advanceRooms()
        if not _G.WorldRooms or not h.actor then return end
        local shroud=h.shroud()
        if not shroud then return end
        -- A map belongs to the level, not to the character it was built for: the floors are the
        -- same for the whole party and the explored area is the party's. Keyed by the scene (level
        -- and character), every turn of a fight handed to the next party member threw the map
        -- away and built it again (2026-12-08: 17 changes of character in a 40-minute session, most
        -- followed by a full build). Another character's height is the height rule's to judge.
        local level=roomLevel()
        local job=h.roomJob
        if job and job.level==level then return end
        local map=h.roomMap
        local p=h.actor.position
        local stale=not map or map.level~=level or math.abs(p[2]-map.refY)>ROOM_LAYER
            or h.time()-map.at>=5 and (map.cells~=shroud.Cells or map.w~=nil and not sampledFloor(map,p))
        if not stale then return end
        local refY,step,anchor,cells=h.actor.position[2],h.actor.stepHeight or 0.6,copy(h.actor.position),shroud.Cells
        job={level=level,began=h.time(),cells=cells}
        h.roomJob=job
        h.startJob("rooms",function() return buildRooms(shroud,refY,step,anchor) end,function(result,err,work)
            if h.roomJob~=job then return end
            h.roomJob=nil
            local y=h.actor and h.actor.position[2] or refY
            if err then
                h.roomMap={level=job.level,cells=job.cells,at=h.time(),refY=y,error=err}
                h.diagnostic("rooms",{error=err}); return
            end
            local built=result or {rooms={},count=0,refY=y}
            built.level=job.level; built.cells=job.cells; built.at=h.time()
            h.roomMap=built; h.roomExitCache={}
            h.diagnostic("rooms",{count=built.count,size=built.w and {built.w,built.d},origin=built.x0 and {built.x0,built.z0},
                buildSeconds=built.at-job.began,slices=work and work.slices,mergeCapHit=built.res and built.res.mergeCapHit})
        end)
    end
    local function cellCenter(map,i)
        return {map.x0+(i%map.w+0.5)*map.cell,map.y[i],map.z0+(i//map.w+0.5)*map.cell}
    end
    -- Room numbers are each build's own: south to north, then west to east (buildRooms).
    -- They do not survive a rebuild. Keeping them did not work either: a rebuilt window matched
    -- almost none of the kept rooms, the list grew to 6676 rooms on WLD_Main_A in one evening
    -- ("Room 5771") and matching and saving it froze the game 0.3 to 1.3 s after every
    -- rebuild (2026-12-08). Stable numbers wait for a room map built once per level.
    -- The room a point is in (nearest labelled cell within a metre), or nil.
    function h.roomAt(point)
        local map=h.roomMap
        if not map or map.level~=roomLevel() or not map.w or math.abs(point[2]-map.refY)>ROOM_LAYER then return nil end
        local i,gx,gz=roomCell(map,point)
        if not i then return nil end
        local label=map.res.label
        if label[i]>=0 then return map.rooms[label[i]] end
        for r=1,2 do
            for dz=-r,r do for dx=-r,r do
                local x,z=gx+dx,gz+dz
                if x>=0 and z>=0 and x<map.w and z<map.d and label[z*map.w+x]>=0 then return map.rooms[label[z*map.w+x]] end
            end end
        end
    end
    -- How much of a room the game's fog still hides, in tens of percent.
    -- Kept per room until the map of rooms or the explored area changes: every unexplored
    -- opening of every scan walked all the cells of its room (2026-12-07, the d-pad lag).
    function h.roomUnexplored(room)
        local map=h.roomMap; local shroud=h.shroud()
        if not map or not shroud or not _G.WorldFrontier then return 0 end
        local cache=h.unexploredCache
        if not cache or cache.map~=map or cache.cells~=shroud.Cells then
            cache={map=map,cells=shroud.Cells,rooms={}}; h.unexploredCache=cache
        end
        if cache.rooms[room] then return cache.rooms[room] end
        local hidden=0
        for _,i in ipairs(room.cells) do
            local p=cellCenter(map,i)
            if _G.WorldFrontier.explored(shroud,p[1],p[3])==false then hidden=hidden+1 end
        end
        cache.rooms[room]=math.floor(hidden/#room.cells*10+0.5)*10
        return cache.rooms[room]
    end
    -- Openings out of a room, each placed in the middle of its gap.
    function h.roomExits(room)
        local map=h.roomMap
        if not map or not map.res then return {} end
        h.roomExitCache=h.roomExitCache or {}
        local cached=h.roomExitCache[room.label]
        if cached then return cached end
        local out={}
        for n,exit in ipairs(_G.WorldRooms.exits(map.res,room.label,map.w,map.d)) do
            local edge=exit.edges[(#exit.edges+1)//2]
            local a,b=cellCenter(map,edge.i),cellCenter(map,edge.j)
            out[#out+1]={id="exit/"..room.label.."/"..exit.to.."/"..n,position={(a[1]+b[1])/2,math.max(a[2],b[2]),(a[3]+b[3])/2},
                inside=a,outside=b,to=map.rooms[exit.to],width=#exit.cells*map.cell}
        end
        h.roomExitCache[room.label]=out
        return out
    end
    -- Whether the game's map shows a room's middle as explored (WH40KRTAccess's test for
    -- naming a destination rather than calling it unexplored).
    function h.roomCentroidSeen(room)
        local shroud=h.shroud()
        if not shroud or not _G.WorldFrontier then return true end
        return _G.WorldFrontier.explored(shroud,room.centroid[1],room.centroid[3])~=false
    end
    -- "Room 4, corridor[, 40% unexplored]"; short leaves out the unexplored share.
    function h.roomDescription(room,short)
        local text=h.format("RoomNumber","Room %s",room.id)..", "..h.translate("RoomClass"..room.class,room.class)
        if short then return text end
        local hidden=h.roomUnexplored(room)
        if hidden>=100 then text=text..", "..h.translate("RoomUnexplored","unexplored")
        elseif hidden>0 then text=text..", "..h.format("RoomUnexploredPercent","%s%% unexplored",hidden) end
        return text
    end
    -- The quest markers the game's map and minimap draw: the HUD data context's
    -- CurrentPlayer.WorldMap.Markers, rows of Type "QuestMarker" (read live 2026-11-27 on the
    -- Nautiloid: "Helm" and "Captive"). WorldPos is x,z and Height is y. The game adds and
    -- removes them as objectives change, so only what a sighted player sees is offered.
    -- The last list is kept for the scene while the HUD is hidden behind a panel.
    local function uiProps(o) return o and soft(function() return o:GetAllProperties() end) or {} end
    local function loca(handle)
        if type(handle)~="string" or handle=="" then return nil end
        local text=soft(function() return Ext.Loca.GetTranslatedString(handle) end)
        return type(text)=="string" and text~="" and text~=handle and text or nil
    end
    -- The people the game's minimap shows, by entity: its markers of Type CharacterEnemy,
    -- CharacterFriendly, CharacterNeutral and Trader, each with the GameObject's EntityUUID. The
    -- game puts a character there when it is within a party member's Sight, at any height and with
    -- no line of sight, and leaves out the dead, the sneaking, the invisible, ambushers and anyone
    -- in a room not yet uncovered (gui::WorldMapMarkerSystem, read from bg3_dx11.exe;
    -- docs/world-navigation.md, "Who the scanner lists"). A sighted player has the minimap on screen at
    -- all times, so these are offered as seen (h.accept). A trader's marker shows at any
    -- distance; it counts here only within the controlled character's sight range.
    -- The party's own members are CharacterParty, drawn in and out of the map's view (an arrow at
    -- its edge, Map.MiniMarkerDataTemplateInAndOutViewport in DataTemplates.xaml): a sighted
    -- player always knows where they are. Left out, one who stood where no one of the party could
    -- see them was out of every list: lenar, 11 m down in the phase spiders' pit, was neither in
    -- comma's allies nor counted by U (2026-12-10).
    local PEOPLE={CharacterEnemy="enemies",CharacterFriendly="allies",CharacterNeutral="neutrals",Trader="neutrals",
        CharacterParty="allies"}
    -- One walk over the map's markers gives both: the quest markers and the people.
    function h.readMinimap(node)
        local markers=uiProps(uiProps(uiProps(soft(function() return node:GetProperty("DataContext") end)).CurrentPlayer).WorldMap).Markers
        if not markers then return nil end
        local quests,people,missing={},{},0
        for i=1,(soft(function() return #markers end) or 0) do
            local m=uiProps(soft(function() return markers[i] end))
            local at=m.WorldPos
            local kind=PEOPLE[tostring(m.Type)]
            if m.Type=="QuestMarker" and type(at)=="table" and tonumber(at[1]) and tonumber(at[2]) and tonumber(m.Height) then
                local quest=uiProps(uiProps(m.JournalItemView).Quest)
                quests[#quests+1]={handle=tostring(m.Name),name=loca(m.Name) or h.translate("Worldquests","quest target"),
                    quest=loca(quest.Title),title=type(quest.Title)=="string" and quest.Title or nil,
                    position={at[1],m.Height,at[2]}}
            elseif kind then
                local id=uiProps(m.GameObject).EntityUUID
                if type(id)=="string" and #id==36 then people[#people+1]={id=id,kind=kind,trader=m.Type=="Trader" or nil}
                else missing=missing+1 end
            end
        end
        if missing~=(h.minimapMissing or 0) then h.minimapMissing=missing; h.diagnostic("minimap-people-without-id",{count=missing}) end
        return quests,people
    end
    function h.readQuestMarkers(node) return (h.readMinimap(node)) end
    function h.readMinimapPeople(node) return select(2,h.readMinimap(node)) end
    -- The journal's open quests as the HUD holds them, journal open or not (read live
    -- 2026-11-28): CurrentPlayer.JournalItemContainers -> QuestViews (and ContainerChildren)
    -- -> Quest { Title, IsMainQuest, Objectives { Description, IsCompleted, ObjectivePriority } }.
    -- Title and Description are the game's handles. The game has no tracked quest of its own:
    -- only the journal's selection and "Show on map", so following is the mod's (h.followed).
    function h.readJournal(node)
        local containers=uiProps(uiProps(soft(function() return node:GetProperty("DataContext") end)).CurrentPlayer).JournalItemContainers
        if not containers then return nil end
        local out,seen={},{}
        local function count(c) return soft(function() return #c end) or 0 end
        local function walk(list,depth)
            for i=1,count(list) do
                local c=uiProps(soft(function() return list[i] end))
                local views=c.QuestViews
                for j=1,count(views) do
                    local view=uiProps(soft(function() return views[j] end))
                    local q=uiProps(view.Quest)
                    local title=type(q.Title)=="string" and q.Title or nil
                    if title and view.QuestIsInProgress~=false and not seen[title] then
                        seen[title]=true
                        local objectives={}
                        local list2=q.Objectives
                        for k=1,count(list2) do
                            local o=uiProps(soft(function() return list2[k] end))
                            if type(o.Description)=="string" then
                                -- The journal entries written under it: the steps already reached.
                                local steps={}
                                local list3=o.Steps
                                for s=1,count(list3) do
                                    local step=uiProps(soft(function() return list3[s] end))
                                    if type(step.Description)=="string" then steps[#steps+1]=step.Description end
                                end
                                objectives[#objectives+1]={handle=o.Description,done=o.IsCompleted==true,
                                    priority=tonumber(o.ObjectivePriority) or 0,steps=steps}
                            end
                        end
                        table.sort(objectives,function(a,b) return a.priority<b.priority end)
                        out[#out+1]={title=title,main=q.IsMainQuest==true,objectives=objectives}
                    end
                end
                if depth<3 then walk(c.ContainerChildren,depth+1) end
            end
        end
        walk(containers,0)
        return out
    end
    function h.questMarkers()
        local now=h.time(); local cache=h.questCache
        if cache and cache.scene==h.scene and now-cache.at<1 then return cache.list,cache.journal end
        local list,journal,people,failed
        local widgets=_G.Pad and soft(_G.Pad.findWidgets) or {}
        for _,widget in ipairs(widgets) do
            if tostring(widget.name):find("Minimap",1,true) then
                local ok,quests,found=pcall(h.readMinimap,widget.node)
                if ok then list,people=quests,found else failed=tostring(quests) end
                journal=soft(function() return h.readJournal(widget.node) end)
                if list then break end
            end
        end
        -- A minimap that could not be read gives no people at all: said when it starts and when
        -- it ends, so a party that shrank in silence is never a mystery again.
        if (failed~=nil)~=(h.minimapFailed~=nil) then
            h.minimapFailed=failed
            h.diagnostic("minimap-unread",{error=failed})
        end
        if list then h.questCache={at=now,list=list,journal=journal,people=people,scene=h.scene}
        elseif cache and cache.scene==h.scene then list,journal=cache.list,cache.journal end
        return list or {},journal
    end
    -- Quests the player follows (Ctrl+Shift+F on a quest row), by quest id, for every save:
    -- a quest no longer open simply has no row.
    local FOLLOW="A11y/quest-follow.json"
    function h.followed()
        if not h.follow then
            local saved=soft(function() return Ext.Json.Parse(Ext.IO.LoadFile(FOLLOW)) end)
            h.follow=type(saved)=="table" and type(saved.quests)=="table" and saved.quests or {}
        end
        return h.follow
    end
    function h.setFollowed(quest,on)
        local set=h.followed(); set[quest]=on and true or nil
        soft(function() Ext.IO.SaveFile(FOLLOW,Ext.Json.Stringify({quests=set})) end)
        return on
    end
    -- Remembered objects and the player's own marks (2026-11-27), each optional in the
    -- navigation settings. Kept per level in A11y/seen-<level>.json and A11y/marks-<level>.json
    -- and shown only where the game's map is explored in this save, so another playthrough of
    -- the same level does not inherit them.
    local REMEMBER={doors=true,containers=true,objects=true,items=true,exits=true,traps=true,corpses=true}
    local function store(prefix)
        local level=roomLevel(); local key=prefix.."/"..level
        h.stores=h.stores or {}
        if h.stores[key] then return h.stores[key] end
        local file="A11y/"..prefix.."-"..level..".json"
        local saved=soft(function() return Ext.Json.Parse(Ext.IO.LoadFile(file)) end)
        local s={file=file,rows=type(saved)=="table" and type(saved.rows)=="table" and saved.rows or {},
            next=type(saved)=="table" and tonumber(saved.next) or 1,dirty=false,savedAt=h.time()}
        h.stores[key]=s; return s
    end
    local function flush(s,force)
        if not s.file or not s.dirty or (not force and h.time()-s.savedAt<5) then return end
        soft(function() Ext.IO.SaveFile(s.file,Ext.Json.Stringify({next=s.next,rows=s.rows,levels=s.levels,
            places=s.places,regions=s.regions})) end)
        s.dirty=false; s.savedAt=h.time()
    end
    -- Everything the party has had in sight, on any level, kept across sessions. The quest
    -- helper names only what is in here (the player's no-spoilers rule, 2026-11-30): a
    -- character not met yet is "someone", an item not seen is "item", a story item in a chest
    -- or on a body is the place to search and never what lies in it.
    -- One file per playthrough, named by the party's avatar (the eoc::tag Avatar component):
    -- a new hero is a new list, so a second game does not name what only the first one met.
    -- An origin hero has the same UUID in every game and shares the list (2026-11-30).
    local function avatarKey()
        local ids={}
        for _,e in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("Avatar") end) or {}) do
            local id=uuid(e); if id then ids[#ids+1]=id end
        end
        table.sort(ids)
        return ids[1]
    end
    local function seenEver()
        local s=h.seenStore
        if s and s.scene==h.scene and s.key then return s end
        local key=avatarKey()
        if s and s.key==key then s.scene=h.scene; return s end
        if s and s.file then flush(s,true) end
        -- No avatar yet (a load in progress): a list kept in memory only, asked again later.
        local file=key and ("A11y/seen-" .. key .. ".json") or nil
        local saved=file and soft(function() return Ext.Json.Parse(Ext.IO.LoadFile(file)) end)
        h.seenStore={file=file,key=key,scene=h.scene,rows=type(saved)=="table" and type(saved.rows)=="table" and saved.rows or {},
            levels=type(saved)=="table" and type(saved.levels)=="table" and saved.levels or {},
            places=type(saved)=="table" and type(saved.places)=="table" and saved.places or {},
            regions=type(saved)=="table" and type(saved.regions)=="table" and saved.regions or {},
            next=1,dirty=false,savedAt=h.time()}
        if s and not s.key then
            for id in pairs(s.rows) do h.seenStore.rows[id]=true end
            for level in pairs(s.levels or {}) do h.seenStore.levels[level]=true end
            for key in pairs(s.places or {}) do h.seenStore.places[key]=true end
            for key in pairs(s.regions or {}) do h.seenStore.regions[key]=true end
            h.seenStore.dirty=true
        end
        return h.seenStore
    end
    function h.noteSeen(entities)
        local s=seenEver()
        for id in pairs(entities) do
            if type(id)=="string" and s.rows[id]~=true then s.rows[id]=true; s.dirty=true end
        end
        flush(s)
    end
    -- The levels this playthrough has been on: an area is named only once visited.
    function h.noteLevel(level)
        local s=seenEver()
        if type(level)=="string" and not s.levels[level] then s.levels[level]=true; s.dirty=true; flush(s,true) end
    end
    function h.visitedLevel(level) return type(level)=="string" and seenEver().levels[level]==true end
    function h.seen(id)
        return type(id)=="string" and (h.visible[id]~=nil or seenEver().rows[id]==true)
    end
    local function onMap(position) return h.fogAt(position)~=false end
    function h.marks() return store("marks").rows end
    function h.addMark(position,label)
        local s=store("marks"); local number=s.next; s.next=number+1
        local name=label and h.format("MarkNamed","Mark %s, %s",number,label) or h.format("MarkNumber","Mark %s",number)
        local row={id="mark/"..number,name=name,position=copy(position)}
        s.rows[#s.rows+1]=row; s.dirty=true; flush(s,true); return row
    end
    function h.removeMark(id)
        local s=store("marks")
        for i,row in ipairs(s.rows) do
            if row.id==id then table.remove(s.rows,i); s.dirty=true; flush(s,true); return row end
        end
    end
    -- Quest targets, one row per open quest (2026-11-28, the player's design): the row says the
    -- quest and its current objective, and holds the quest's targets, browsed inside the row
    -- (Shift+Page Up/Down). As the story moves, the journal's objective changes and so does
    -- the row. Followed quests (h.followed) come first; a11y-world sorts.
    --
    -- Which targets, by the quest helper level (navigation setting):
    --   off, hints  the map's own markers of the quest (what a sighted player sees);
    --   guide       + what the open objectives point at in the game's journal tables
    --               (objective -> marker -> UUID, Nav.questMarks) where the map draws nothing
    --               within 3 m, and the objects the story scripts say move this quest
    --               (QuestTriggers: take, open, read, use, go, defeat), story items among them
    --               (the server's list, WorldServer.storyItems), on explored ground only;
    --   lead        the same anywhere on the level ("Проводник").
    -- Story items no open quest's scripts name are one more row of their own at guide and lead.
    local function questOf(journalQuest)
        local qd=_G.QuestData
        if not qd then return nil end
        for _,o in ipairs(journalQuest.objectives) do
            local oid=qd.oh and qd.oh[o.handle]
            local row=oid and qd.obj and qd.obj[oid]
            if row and row[1] then return row[1] end
        end
        h.questByTitle=h.questByTitle or {}
        if next(h.questByTitle)==nil then
            for qid,q in pairs(qd.q or {}) do if q[1] and not h.questByTitle[q[1]] then h.questByTitle[q[1]]=qid end end
        end
        return h.questByTitle[journalQuest.title]
    end
    local function catRank(qid)
        local qd=_G.QuestData
        local q=qd and qd.q and qd.q[qid]
        local c=q and qd.cat and qd.cat[q[2]]
        return c and c[1] or 0
    end
    -- Whether an item sits, through bags, in a party member's inventory.
    -- The party on the controlled character's level, wherever its members stand (U judges the
    -- party from it): the game shows every member's portrait and draws each on the minimap.
    -- Companions waiting in camp are on the camp's level and are not counted; the dead are not,
    -- as the scanner lists them with the bodies.
    function h.party()
        local me=h.actor and h.actor.entity
        local function levelOf(e)
            local name=soft(function() return e.Level.LevelName end)
            return name~=nil and tostring(name)~="" and tostring(name) or nil
        end
        local level=me and levelOf(me)
        if not level then return nil end
        local out={}
        for _,e in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent("PartyMember") end) or {}) do
            local id=soft(function() return tostring(e.Uuid.EntityUuid) end)
            local p=soft(function() return _G.Nav.positionOf(e) end)
            if id and p and not component(e,"Death") and levelOf(e)==level then
                local hp=soft(function() return e.Health.Hp end)
                out[#out+1]={id=id,entity=e,position=p,name=soft(function() return _G.Nav.nameOf(e) end) or id,
                    downed=type(hp)=="number" and hp<=0 or nil}
            end
        end
        -- The controlled character is a member itself: a list without anyone was not read, and
        -- U falls back to the scanner's party mark rather than counting no party at all.
        return #out>0 and out or nil
    end
    function h.partyHolds(entity)
        local inner=entity
        for _=1,4 do
            local owner=soft(function() return inner.InventoryMember.Inventory.InventoryIsOwned.Owner end)
            if not owner then return false end
            if component(owner,"PartyMember") then return true end
            inner=owner
        end
        return false
    end
    function h.questRows(out,options,actor)
        local help=options and options.questHelp or "hints"
        local more=help=="guide" or help=="lead"
        h.storyWanted=more
        local markers,journal=h.questMarkers()
        local follow=h.followed()
        local rows,byTitle={},{}
        local function row(title)
            local r=byTitle[title]
            if r then return r end
            r={id="questrow/"..title,kind="quests",questRow=true,visible=true,marker=true,name=loca(title) or title,
                title=title,targets={}}
            byTitle[title]=r; rows[#rows+1]=r
            return r
        end
        local ask={}
        for _,q in ipairs(journal or {}) do
            local r=row(q.title)
            r.main=q.main; r.questId=questOf(q)
            r.rank=r.questId and catRank(r.questId) or 0
            -- Steps already reached: the journal entries under its objectives (QuestData.sh),
            -- and what the server says the story reached (h.questSteps). The HUD's journal copy
            -- is rebuilt only when the journal opens, so the server's answer is the fresh one.
            r.reached={}
            local qd=_G.QuestData
            local sh=qd and qd.sh
            for _,o in ipairs(q.objectives) do
                for _,handle in ipairs(o.steps or {}) do
                    local step=sh and sh[handle]
                    if step and step[2] then r.reached[step[2]]=true end
                end
                if not o.done then
                    r.objectives=r.objectives or {}
                    r.objectives[#r.objectives+1]=o.handle
                    r.objective=r.objective or loca(o.handle)
                end
            end
            local steps=r.questId and qd and qd.steps and qd.steps[r.questId]
            if steps then
                local ids,newest,newestAt={},nil,0
                local heard=_G.Nav.stepsHeard or {}
                r.stepObjective={}
                for _,s in ipairs(steps) do
                    ids[#ids+1]=s[1]
                    r.stepObjective[s[1]]=s[3]
                    local key=r.questId.."/"..s[1]
                    if h.questSteps and h.questSteps[key] or heard[key] then
                        r.reached[s[1]]=true
                        -- A step that completes the quest ends its row.
                        if type(s[3])=="string" and s[3]:find("_COMPLETION$") then r.finished=true end
                    end
                    local at=tonumber(heard[key])
                    if at and at>newestAt then newest,newestAt=s,at end
                end
                ask[#ask+1]={id=r.questId,steps=ids}
                if h.questSteps and h.questSteps[r.questId.."/#closed"] then r.finished=true end
                -- A step heard this session is newer than the HUD's journal: its objective is the
                -- current one (journal order cannot tell, alternatives sit side by side in it).
                local oid=newest and newest[3]
                local obj=oid and qd.obj and qd.obj[oid]
                if obj and obj[2] then
                    r.objectives={obj[2]}; r.objective=loca(obj[2]) or r.objective
                end
            end
            -- The objectives open now, by id, for the script targets below.
            r.current={}
            for _,handle in ipairs(r.objectives or {}) do
                local oid=qd and qd.oh and qd.oh[handle]
                if oid then r.current[oid]=true end
            end
        end
        h.questAsk=ask
        local function target(r,t)
            -- The map's own marker already covers what stands within 3 m of it.
            if t.journal or t.trigger then
                for _,old in ipairs(r.targets) do if distance(old.position,t.position)<3 then return end end
            end
            t.kind="quests"; t.visible=true; t.marker=true; t.questMarker=true; t.near=t.near or 3; t.quest=r.name
            r.targets[#r.targets+1]=t; h.markers[t.id]=t
        end
        for _,m in ipairs(markers) do
            local r=row(m.title or m.quest or "?")
            if not r.objectives and m.quest then r.name=m.quest end
            target(r,{id=string.format("quest/%s/%.0f/%.0f/%.0f",m.handle,m.position[1],m.position[2],m.position[3]),
                position=copy(m.position),name=m.name})
        end
        local claimed={}
        h.regionAsk={}
        if more then
            local allowed=function(p) return help=="lead" or onMap(p) end
            -- Where an open objective's target stands on another level (goal 4, 2026-11-30): the
            -- journal's own markers name their level; a script object the client does not hold
            -- is asked of the server (Osi.GetRegion).
            local levelNow=roomLevel()
            local function remote(r,level)
                if type(level)=="string" and level~=levelNow then r.remote=r.remote or {}; r.remote[level]=true end
            end
            local qdata=_G.QuestData
            for _,r in ipairs(rows) do
                for _,handle in ipairs(r.objectives or {}) do
                    local oid=qdata and qdata.oh and qdata.oh[handle]
                    local o=oid and qdata.obj and qdata.obj[oid]
                    for i=3,o and #o or 0 do
                        for _,m in ipairs(qdata.mk and qdata.mk[o[i]] or {}) do remote(r,m[1]) end
                    end
                end
            end
            local triggers=_G.QuestTriggers
            local story=h.storyItems and h.storyItems.level==h.level and h.storyItems.list or {}
            local storyById={}
            for _,s in ipairs(story) do if type(s.id)=="string" then storyById[s.id]=s end end
            for _,r in ipairs(rows) do
                for _,handle in ipairs(r.objectives or {}) do
                    local ok,marks=pcall(_G.Nav.questMarks,{handle=handle})
                    for _,m in ipairs(ok and type(marks)=="table" and marks or {}) do
                        local id=uuid(m.entity)
                        if id and type(m.pos)=="table" then
                            target(r,{id="objective/"..tostring(m.marker).."/"..id,position=copy(m.pos),journal=true,
                                name=h.seen(id) and m.name or h.translate("h036798aag09c4g43abg9d5dg1e2c5153d973","target")})
                        end
                    end
                end
                for _,id in ipairs(triggers and r.questId and triggers.byQuest[r.questId] or {}) do
                    -- An object is done with once every step it moves in this quest is reached:
                    -- in the journal, or heard as the story's QuestUpdate (Nav.stepsHeard), since
                    -- some steps never reach the journal (FoundRune).
                    local act,open=nil,false
                    local heard=_G.Nav.stepsHeard or {}
                    for _,t in ipairs(triggers.t[id] or {}) do
                        -- Only what moves the objective open now: later steps of the quest
                        -- would give its course away (2026-11-28, Act 1's whole map at once).
                        local now=r.stepObjective and r.current and r.current[r.stepObjective[t[2]] or ""]
                        if t[1]==r.questId and now and not r.reached[t[2]] and not heard[t[1].."/"..t[2]] then
                            -- The act is an open step's, and "defeat" only when no other open
                            -- step names the object: an object both to talk to and to defeat is
                            -- offered for talking, which tells of no fight (2026-11-30).
                            open=true
                            if act==nil or act=="defeat" then act=t[3] end
                        end
                    end
                    local s=storyById[id]
                    local p,name,body,storyTarget
                    claimed[id]=s and true or claimed[id]
                    -- "Defeat" tells of a fight to come, and of a choice the player has not
                    -- seen offered: never a target (no-spoilers rule, 2026-11-30).
                    if act=="defeat" then open=false end
                    if s then
                        p=type(s.position)=="table" and tonumber(s.position[1]) and {s.position[1],s.position[2],s.position[3]}
                        body=s.body==true
                        if s.holderName then
                            -- In a chest or on a body: where to search, never what lies there.
                            -- A body is named only once seen (a name of someone not met).
                            act="search"
                            name=(not body or h.seen(s.holder)) and loca(s.holderName)
                                or h.translate("QuestUnseenBody","body")
                        else
                            storyTarget=h.seen(id)
                            name=storyTarget and loca(s.name) or nil
                        end
                    else
                        local e=soft(function() return Ext.Entity.Get(id) end)
                        -- And by its own state: taken by the party (live 2026-11-28: the rune,
                        -- picked up, stood on Tav and was still offered), or defeated.
                        if e and act=="take" and h.partyHolds(e) then open=false end
                        if e and act=="defeat" and component(e,"Death") then open=false end
                        -- A speaker who died, or who already travels with us, is no lead.
                        if e and act=="talk" and (component(e,"Death") or component(e,"PartyMember")) then open=false end
                        if open and not e then
                            if #h.regionAsk<64 then h.regionAsk[#h.regionAsk+1]=id end
                            remote(r,h.regions and h.regions[id])
                        end
                        p=open and e and _G.Nav.positionOf(e)
                        name=e and h.seen(id) and _G.Nav.nameOf(e) or nil
                    end
                    -- Not seen yet: said by what the step wants, not by its name.
                    if not name then
                        if act=="talk" then name=h.translate("QuestUnseenCharacter","someone")
                        elseif act=="take" or act=="read" or act=="open" or act=="use" then
                            name=h.translate("QuestUnseenItem","item")
                        else name=h.translate("h036798aag09c4g43abg9d5dg1e2c5153d973","target") end
                    end
                    if open and p and allowed(p) then
                        target(r,{id="trigger/"..id,position=copy(p),trigger=true,act=act,storyTarget=storyTarget==true,
                            body=body,name=name})
                    end
                end
            end
            -- Story items no open quest's scripts name: only on explored ground and within the
            -- scanner's range, at both levels. They belong to quests not yet open, and on
            -- Act 1's map "lead" listed them all, a spoiler of the act (2026-11-28). And only
            -- items lying where the party has seen them: one in a chest or on a body would tell
            -- what is inside before it is searched (2026-11-30).
            local loose
            local range=options and tonumber(options.range) or 40
            local here=actor and actor.position
            for _,s in ipairs(story) do
                local p=type(s.position)=="table" and tonumber(s.position[1]) and {s.position[1],s.position[2],s.position[3]}
                if p and type(s.id)=="string" and not claimed[s.id] and not s.holderName and h.seen(s.id)
                    and onMap(p) and (not here or distance(here,p)<=range) then
                    loose=loose or {id="questrow/story",kind="quests",questRow=true,visible=true,marker=true,storyRow=true,
                        name=h.translate("OtherStoryItems","Other story items"),targets={},rank=-1}
                    target(loose,{id="story/"..s.id,position=p,storyTarget=true,
                        name=loca(s.name) or h.translate("h489da407g8c63g442bgb59dg4f13763ceedd","story item")})
                end
            end
            if loose then loose.quest=nil; for _,t in ipairs(loose.targets) do t.quest=nil end; rows[#rows+1]=loose end
        end
        -- The journal: each quest's objective once, then every change of it.
        h.objectivesHeard=h.objectivesHeard or {}
        for _,r in ipairs(rows) do
            local id=r.questId or r.title
            if id and r.objective and not r.finished and h.objectivesHeard[id]~=r.objective then
                h.objectivesHeard[id]=r.objective
                h.playtest("objective",{quest=r.name,questId=r.questId,objective=r.objective,targets=#r.targets})
            end
        end
        for _,r in ipairs(rows) do
            r.followed=r.questId and follow[r.questId]==true or nil
            -- A row stands where its first target is; one with no target, where the party is.
            r.position=r.targets[1] and copy(r.targets[1].position) or copy(actor and actor.position or {0,0,0})
            -- A finished quest has no row, whatever the HUD's journal copy still says.
            if not r.finished then out[#out+1]=r; h.markers[r.id]=r end
        end
    end
    -- The game's navigation portals (a11y-portaldata) are the doors, hatches and ladders that
    -- join the walkable islands of a level. A door can carry the party hundreds of metres
    -- (live 2026-12-01: a door by the village led into a cave 600 m off; its way back was a
    -- stone door 8 m from the arrival, lost from the scanner once the party moved on).
    -- A jump of the character onto a portal's far end is that portal taken: the portal from the
    -- arrival's island whose far end is where the party stood is the way back, kept per level
    -- (A11y/way-back.json) so a save loaded inside still knows it.
    local WAY_BACK="A11y/way-back.json"
    local function wayBack()
        if h.wayBackRows==nil then
            local saved=soft(function() return Ext.Json.Parse(Ext.IO.LoadFile(WAY_BACK)) end)
            h.wayBackRows=type(saved)=="table" and saved or {}
        end
        return h.wayBackRows
    end
    function h.noteJump(from,to)
        local rows=_G.Nav and _G.Nav.portalTables and _G.Nav.portalTables()
        if not rows or not from or not to then return end
        local arrive,best
        for i,r in ipairs(rows) do
            local d=distance(to,{r[4],r[5],r[6]})
            if d<=8 and distance(from,{r[1],r[2],r[3]})<=12 and (not best or d<best) then arrive,best=i,d end
        end
        if not arrive then return end
        local a=rows[arrive]
        local back,bd
        for i,r in ipairs(rows) do
            if r[7]==a[8] then
                local d=distance({r[4],r[5],r[6]},{a[1],a[2],a[3]})
                if d<=15 and (not bd or d<bd) then back,bd=i,d end
            end
        end
        if not back then return end
        local level=roomLevel()
        wayBack()[level]={row=back,region=a[8],source={rows[back][1],rows[back][2],rows[back][3]}}
        h.diagnostic("way-back",{level=level,row=back,region=a[8],from=copy(from),to=copy(to)})
        soft(function() Ext.IO.SaveFile(WAY_BACK,Ext.Json.Stringify(h.wayBackRows)) end)
    end
    -- Ways off the character's island, listed among the exits wherever the cursor is: the way
    -- back always while on that island, and any other portal whose door or ladder the party
    -- has seen, within the scanner's range of the cursor (an unseen hidden door is not given
    -- away). Named by what stands at the portal (the level index), else "way out".
    h.portalThing={}
    -- What stands at portal row i's door end (the level index's nearest thing within 5 m): its
    -- uuid, false when nothing does, nil while the index is not loaded. Kept per level and row.
    function h.portalThingAt(level,i,r)
        local key=level.."/"..i
        if h.portalThing[key]==nil then
            local nav=_G.Nav
            local index=nav and nav.levelIndex and nav.levelIndex()
            local src={r[1],r[2],r[3]}
            local best,bd=false,nil
            for u,row in pairs(index or {}) do
                if row.x then
                    local d=distance(src,{row.x,row.y,row.z})
                    if d<=5 and (not bd or d<bd) then best,bd=u,d end
                end
            end
            if index then h.portalThing[key]=best end
        end
        return h.portalThing[key]
    end
    -- A passage's name as the party sees it: the game's own name for the thing ("Деревянный
    -- люк"), else what the level index calls it (its kinds are coarse: a hatch on a door's
    -- template was "door"), once the party has seen it; nil before (a hidden hatch is not
    -- given away by a walk).
    function h.passageName(id)
        if not (id and h.seen(id)) then return nil end
        local entity=soft(function() return Ext.Entity.Get(id) end)
        local name=entity and h.entityName(entity)
        if name then return name end
        local nav=_G.Nav
        local index=nav and nav.levelIndex and nav.levelIndex()
        return index and index[id] and index[id].kind or nil
    end
    -- The first passage of the way to a goal on another island of this level, through the
    -- game's navigation portals (Nav.routeTo, as the place rows' entrances): where its near
    -- end stands and the thing there (h.portalThingAt). nil on the same island or with no
    -- chain known. For a walk the game finds no route for (live 2026-12-13: nine of eleven
    -- passages within 140 m of Tav had no route through them, PortalData knew all eleven).
    -- Whether the walker can use a passage: the game's own conditions on its Teleport use
    -- (live 2026-12-13: the stony crevice c18fb5f5 by the blighted village asks
    -- "Tagged('WEIGHT_SMALL', context.Source) or Tagged('WEIGHT_TINY', context.Source)", the
    -- burrow fcf824fd only WEIGHT_TINY, and I on the crevice did nothing for Tav, WEIGHT_MEDIUM).
    -- Only conditions made of Tagged(<tag>, context.Source) joined by "or" are read; anything
    -- else, or InteractionDisabled, counts as not for a plain walk. Returns usable, and when the
    -- tags are sizes only, the smallest size that fits ("small" or "tiny").
    local SIZE_TAGS={WEIGHT_SMALL="small",WEIGHT_TINY="tiny"}
    function h.passageUsable(id,walker)
        local e=soft(function() return Ext.Entity.Get(id) end)
        if not e then return true end
        if soft(function() return e.InteractionDisabled~=nil end) then return false end
        local teleports=0
        for _,use in ipairs(soft(function() return e.UseAction.UseActions end) or {}) do
            if tostring(use.Type)=="Teleport" then
                teleports=teleports+1
                local condition=tostring(use.Conditions or "")
                if condition:match("^%s*$") then return true end
                local wanted={}
                local rest=condition:gsub("Tagged%(%s*'([%w_]+)'%s*,%s*context%.Source%s*%)",function(tag) wanted[#wanted+1]=tag; return "" end)
                if #wanted>0 and rest:gsub("%s+or%s+",""):match("^%s*$") then
                    local has={}
                    for _,guid in ipairs(soft(function() return walker.Tag.Tags end) or {}) do
                        local name=soft(function() return Ext.StaticData.Get(guid,"Tag").Name end)
                        if name then has[tostring(name)]=true end
                    end
                    local sizes,fits=true,nil
                    for _,tag in ipairs(wanted) do
                        if has[tag] then return true end
                        if not SIZE_TAGS[tag] then sizes=false
                        elseif SIZE_TAGS[tag]=="small" or not fits then fits=SIZE_TAGS[tag] end
                    end
                    return false,sizes and fits or nil
                end
                return false
            end
        end
        return true
    end
    -- A passage the server says is locked (the object states of what is in sight, as for doors
    -- on the way): live 2026-12-13 the old wooden doors c899d16c, used by the walk, made the
    -- game show that a key or picking the lock is needed, and the walk only heard nothing happen.
    function h.passageLocked(id)
        local state=id and h.states and h.states[id]
        return type(state)=="table" and state.locked==true
    end
    function h.passageOnWay(from,goal,walker)
        local nav=_G.Nav
        if not (nav and nav.routeTo and nav.portalTables and from and goal) then return nil end
        local route=soft(function() return nav.routeTo(goal,from,{uncapped=true}) end)
        if not (route and route.first and route.firstIndex) then return nil end
        local rows=nav.portalTables()
        local row=rows and rows[route.firstIndex]
        local thing=row and h.portalThingAt(roomLevel(),route.firstIndex,row) or nil
        -- The level index knows things by template, and may not be loaded: else the passage
        -- or ladder item itself nearest the portal's near end, within 5 m.
        if not thing and row then
            local src,bd={row[1],row[2],row[3]},nil
            for _,component in ipairs({"ItemPortal","Ladder"}) do
                for _,e in ipairs(soft(function() return Ext.Entity.GetAllEntitiesWithComponent(component) end) or {}) do
                    local p=soft(function() return e.Transform.Transform.Translate end)
                    local d=p and distance(src,{p[1],p[2],p[3]})
                    if d and d<=5 and (not bd or d<bd) then thing,bd=uuid(e),d end
                end
            end
        end
        local usable,fits=true,nil
        if thing then usable,fits=h.passageUsable(thing,walker) end
        return {id=thing or nil,position={route.first[1],route.first[2],route.first[3]},hops=route.hops,
            name=thing and h.passageName(thing) or nil,disabled=not usable or nil,fits=fits}
    end
    function h.portalExits(out,center,range,actor)
        local nav=_G.Nav
        local rows=nav and nav.portalTables and nav.portalTables()
        if not rows or not actor then return end
        local here=nav.regionOf(actor.position)
        if not here then return end
        local level=roomLevel()
        local back=wayBack()[level]
        local backRow=type(back)=="table" and back.region==here and rows[back.row]
            and back.source and distance(back.source,{rows[back.row][1],rows[back.row][2],rows[back.row][3]})<1
            and back.row or nil
        local byId={}
        for _,item in ipairs(out) do if item.id then byId[item.id]=item end end
        for i,r in ipairs(rows) do
            local src={r[1],r[2],r[3]}
            if r[7]==here and r[8]~=here and (i==backRow or distance(center,src)<=range) then
                local thing=h.portalThingAt(level,i,r)
                local item=thing and byId[thing]
                if not item and (i==backRow or thing and h.seen(thing)) then
                    local entity=thing and soft(function() return Ext.Entity.Get(thing) end)
                    item=entity and record(entity,thing,"visible") or nil
                    if not item then
                        item={id=thing or ("portal/"..level.."/"..i),name=h.translate("WayOut","way out"),kind="exits",
                            position=copy(src),visible=true}
                    end
                    item.remembered=true; item.marker=true; item.portal=true; item.near=2
                    out[#out+1]=item; h.markers[item.id]=item; byId[item.id]=item
                end
                if item then
                    item.roomExit=true
                    if i==backRow then item.leads=h.translate("WayYouCameIn","the way you came in")
                    else item.leads=h.translate("LeadsOutOfThisArea","leads out of this area") end
                end
            end
        end
    end
    -- A quest whose targets all stand on other levels (goal 4): lead out of this one. A found
    -- fast-travel shrine of that level is the way (the map's own travel); else the nearest
    -- unexplored opening here, said as the way toward the target. The level is named only once
    -- the party has been there (no-spoilers rule).
    --
    -- And a quest with no target at all (goal 5, the no-spoilers rule's own words): in a fight
    -- "fight; when it is quiet, a target will appear"; otherwise "no target on the map" and the
    -- nearest unexplored opening to go to now; with nothing left unexplored, say so.
    function h.leadToOtherLevels(out,actor,options)
        local places=_G.PlaceData
        local unlocked=_G.Nav and _G.Nav.wpUnlocked
        local here=actor and actor.position
        local help=options and options.questHelp or "hints"
        local function nearestUnexplored()
            local best,gap
            if not here then return nil end
            for _,m in ipairs(out) do
                if m.kind=="unexplored" and m.position then
                    local d=distance(here,m.position)
                    if not gap or d<gap then best,gap=m,d end
                end
            end
            return best
        end
        local function add(r,t)
            t.kind="quests"; t.visible=true; t.marker=true; t.questMarker=true; t.near=t.near or 3; t.quest=r.name
            r.targets[#r.targets+1]=t; h.markers[t.id]=t
            r.position=copy(t.position)
        end
        for _,r in ipairs(out) do
            if r.questRow and not r.storyRow and #r.targets==0 and help~="off" and actor and actor.combat then
                r.noTarget="combat"
            end
        end
        for _,r in ipairs(out) do
            if r.questRow and r.remote and #r.targets==0 and not r.noTarget then
                local levels={}
                for level in pairs(r.remote) do levels[#levels+1]=level end
                table.sort(levels)
                local level=levels[1]
                local area=h.visitedLevel(level) and places and places.lvl and loca(places.lvl[level]) or nil
                local t
                for _,w in ipairs(places and places.wp and places.wp[level] or {}) do
                    if unlocked and unlocked[tostring(w[1])] then
                        local name=_G.Nav.wpName and _G.Nav.wpName(w) or loca(w[2]) or h.translate("Waypoint","waypoint")
                        t={id="travel/"..level,travel=true,position=copy(here or {0,0,0}),area=area,
                            name=h.format("QuestFastTravel","fast travel: %s",name)}
                        break
                    end
                end
                if not t and here then
                    local best,gap
                    for _,m in ipairs(out) do
                        if m.kind=="unexplored" and m.position then
                            local d=distance(here,m.position)
                            if not gap or d<gap then best,gap=m,d end
                        end
                    end
                    if best then
                        t={id="toward/"..tostring(best.id),position=copy(best.position),near=3,area=area,
                            name=h.translate("QuestTowardTarget","passage toward the target")}
                    end
                end
                r.otherArea=area or true
                if t then t.otherLevel=true; add(r,t) end
            end
        end
        for _,r in ipairs(out) do
            if r.questRow and not r.storyRow and #r.targets==0 and not r.noTarget and help~="off" then
                local m=nearestUnexplored()
                if m then
                    add(r,{id="explore/"..tostring(m.id),position=copy(m.position),near=3,explore=true,
                        name=h.translate("QuestExploreHere","unexplored place")})
                    r.noTarget="map"
                else r.noTarget="explored" end
            end
        end
    end
    -- Unexplored places (the Unexplored category's "places" subcategory): the named places of
    -- this level (a11y-placedata: the story's own subregions with their outlines) that the
    -- party has neither stood in nor seen most of on the game's map. A sighted player sees the
    -- fogged map and knows where the world goes on; this is that, for choosing where to head
    -- (the player's idea, 2026-12-12). A row has no name unless the placeNames setting is on:
    -- a place's name can tell what waits there (the no-spoilers rule).
    -- A place inside another unexplored place is left to it (a grove is one row, not its pond
    -- and chambers); it comes up once the larger place is explored and it is not.
    -- No place is dropped for want of a way in (the player's condition, 2026-12-12): one on
    -- another walkable island of the level (interiors stand hundreds of metres off the building
    -- they belong to) is led to through the doors between the islands (Nav.routesFrom over the
    -- game's navigation portals). Its row then stands at the first door's place, "entrance",
    -- with what stands there when the party has seen it, until the party is on the place's
    -- own island. With no chain of doors known it is still listed, "no known way in".
    -- Explored on the map counts only on an island the party has stood on: the map is one
    -- layer, and fog cleared on the ground above must not pass for a cave below it.
    local PLACE_SHARE=0.5   -- explored this much on the map: seen
    local PLACE_PROBES=8    -- fog probes per side of each outline's box (64 at most)
    local PLACE_Y=3         -- metres above and below an outline's band that still count
    local PLACE_NEAR=3
    local PLACE_FOG_FOR=3   -- seconds a place's explored share is kept
    local function inRing(row,pos)
        local ring=row[8]; local count=type(ring)=="table" and math.floor(#ring/2) or 0
        if count<3 then return false end
        if pos[2] and (pos[2]<row[6]-PLACE_Y or pos[2]>row[7]+PLACE_Y) then return false end
        local x,z=pos[1],pos[3]; local inside,j=false,count
        for i=1,count do
            local xi,zi,xj,zj=ring[i*2-1],ring[i*2],ring[j*2-1],ring[j*2]
            if (zi>z)~=(zj>z) and x<(xj-xi)*(z-zi)/(zj-zi)+xi then inside=not inside end
            j=i
        end
        return inside
    end
    h.placeInRing=inRing
    -- Area and centroid of an outline (shoelace); nil for a bare point.
    local function ringShape(ring)
        local count=type(ring)=="table" and math.floor(#ring/2) or 0
        if count<3 then return 0 end
        local a,cx,cz=0,0,0
        for i=1,count do
            local j=i%count+1
            local x1,z1,x2,z2=ring[i*2-1],ring[i*2],ring[j*2-1],ring[j*2]
            local c=x1*z2-x2*z1
            a=a+c; cx=cx+(x1+x2)*c; cz=cz+(z1+z2)*c
        end
        if math.abs(a)<1e-6 then return 0 end
        return math.abs(a)/2,cx/(3*a),cz/(3*a)
    end
    -- The level's places, one group per place id (a place of several floors has an outline
    -- per floor): rows, area, the point it stands at, fog probes inside it, and the smallest
    -- larger place it lies in. Built once per level.
    h.placeGroups={}
    function h.placeGroupsOf(level)
        local known=h.placeGroups[level]
        if known~=nil then return known or nil end
        local rows=_G.PlaceData and _G.PlaceData.sub and _G.PlaceData.sub[level]
        if type(rows)~="table" then h.placeGroups[level]=false; return nil end
        local byId,list={},{}
        for _,row in ipairs(rows) do
            local id=tostring(row[1]); local g=byId[id]
            if not g then g={id=id,handle=row[2],rows={},area=0,probes={}}; byId[id]=g; list[#list+1]=g end
            g.rows[#g.rows+1]=row
            local a=ringShape(row[8])
            g.area=g.area+a
            if not g.main or a>g.mainArea then g.main,g.mainArea=row,a end
        end
        for _,g in ipairs(list) do
            for _,row in ipairs(g.rows) do
                local ring=row[8]
                if type(ring)=="table" and #ring>=6 then
                    local x0,x1,z0,z1=math.huge,-math.huge,math.huge,-math.huge
                    for i=1,#ring,2 do
                        x0,x1=math.min(x0,ring[i]),math.max(x1,ring[i]); z0,z1=math.min(z0,ring[i+1]),math.max(z1,ring[i+1])
                    end
                    for a=0,PLACE_PROBES-1 do
                        for b=0,PLACE_PROBES-1 do
                            local p={x0+(x1-x0)*(a+0.5)/PLACE_PROBES,row[4],z0+(z1-z0)*(b+0.5)/PLACE_PROBES}
                            if inRing(row,p) then g.probes[#g.probes+1]=p end
                        end
                    end
                end
            end
            local row=g.main
            local _,cx,cz=ringShape(row[8])
            local center={cx or row[3],row[4],cz or row[5]}
            -- A bent outline's centroid can lie outside it: its probe nearest the centroid then.
            if cx and not inRing(row,center) then
                local best,gap
                for _,p in ipairs(g.probes) do
                    local d=distance(p,center)
                    if inRing(row,p) and (not gap or d<gap) then best,gap=p,d end
                end
                if best then center=copy(best) end
            end
            g.center=center
            if #g.probes==0 then g.probes[1]=copy(center) end
        end
        for _,g in ipairs(list) do
            for _,p in ipairs(list) do
                if p~=g and p.area>g.area and (not g.parent or p.area<g.parent.area) then
                    for _,row in ipairs(p.rows) do
                        if inRing(row,g.center) then g.parent=p; break end
                    end
                end
            end
        end
        h.placeGroups[level]=list
        return list
    end
    local function placeRegion(point)
        local nav=_G.Nav
        return nav and nav.regionOf and soft(function() return nav.regionOf(point) end) or nil
    end
    -- Whether a place counts as explored: stood in, or most of it explored on the game's map
    -- on an island the party has stood on.
    local function placeExplored(level,g,s)
        if s.places[level.."/"..g.id] then return true end
        local region=placeRegion(g.center)
        if region and not s.regions[level.."/"..tostring(region)] then return false end
        local now=h.time()
        if not g.fog or now-g.fog.at>=PLACE_FOG_FOR then
            local seen,asked=0,0
            for _,p in ipairs(g.probes) do
                local fog=h.fogAt(p)
                if fog~=nil then asked=asked+1; if fog then seen=seen+1 end end
            end
            g.fog={at=now,share=asked>0 and seen/#g.probes or 0}
        end
        return g.fog.share>=PLACE_SHARE
    end
    -- A place the party was walked to and got to counts as stood in: its point lies inside it,
    -- but within PLACE_NEAR of it the party can still stand just past its edge.
    function h.placeVisited(id)
        local level,gid=tostring(id or ""):match("^place/(.+)/([^/]+)$")
        if not level then return false end
        local s=seenEver()
        if not s.places[level.."/"..gid] then s.places[level.."/"..gid]=true; s.dirty=true; flush(s) end
        return true
    end
    function h.unexploredPlaces(out,actor,options)
        local here=actor and actor.position
        if not here then return end
        local level=roomLevel()
        local groups=h.placeGroupsOf(level)
        if not groups then return end
        local s=seenEver()
        -- Where the party stands now is explored, with every place around it.
        local region=placeRegion(here)
        if region and not s.regions[level.."/"..tostring(region)] then s.regions[level.."/"..tostring(region)]=true; s.dirty=true end
        for _,g in ipairs(groups) do
            local key=level.."/"..g.id
            if not s.places[key] then
                for _,row in ipairs(g.rows) do
                    if inRing(row,here) then s.places[key]=true; s.dirty=true; break end
                end
            end
        end
        flush(s)
        local open={}
        for _,g in ipairs(groups) do open[g]=not placeExplored(level,g,s) end
        h.placeVia=h.placeVia or {}
        -- Nameless places behind the same door are one row (live 2026-12-17: thirty times
        -- "Unexplored place, entrance: door, south, 3.2 m"). Named, each keeps its own.
        local behind={}
        local nav=_G.Nav
        local rows=nav and nav.portalTables and nav.portalTables()
        local routes
        for _,g in ipairs(groups) do
            local inside=false
            local p=g.parent
            while p do if open[p] then inside=true; break end; p=p.parent end
            if open[g] and not inside then
                -- The point to walk to: walkable ground inside the place, nearest its middle, at
                -- the floor nearest the place's own height (every floor at a probe is tried,
                -- GetHeightsAt). Not the party's island first: a place inside a cave stands on
                -- another island and is led to through its entrance below (live 2026-12-12, the
                -- owlbear's nest: taken on the ground outside, the walk "arrived" beside the cave
                -- entrance and never named it). Chosen again when the party is on another island.
                local regionKey=tostring(region)
                if g.targetRegion~=regionKey then g.target,g.targetTried=nil,nil end
                if not g.target and (not g.targetTried or h.time()-g.targetTried>=10) then
                    g.targetTried=h.time(); g.targetRegion=regionKey
                    local probes={}
                    for _,q in ipairs(g.probes) do probes[#probes+1]=q end
                    table.sort(probes,function(a,b) return distance(a,g.center)<distance(b,g.center) end)
                    -- Only ground inside the place, its outline and its heights: a floor above
                    -- or below it is another place (live 2026-12-12, the owlbear's nest: a point
                    -- outside its band was "arrived at" again and again, never counted).
                    local function inside(p)
                        for _,row in ipairs(g.rows) do if inRing(row,p) then return true end end
                        return false
                    end
                    local plain
                    for i=1,math.min(#probes,8) do
                        local q=probes[i]
                        plain=plain or h.surface(q)
                        local floors={}
                        for _,y in ipairs(soft(function() return h.heights(q[1],q[3]) end) or {}) do floors[#floors+1]=y end
                        table.sort(floors,function(a,b) return math.abs(a-q[2])<math.abs(b-q[2]) end)
                        for _,y in ipairs(floors) do
                            local ground=h.surface({q[1],y,q[3]})
                            if ground and inside(ground) then g.target=copy(ground); break end
                        end
                        if g.target then break end
                    end
                    if not g.target and plain then g.target=copy(plain) end
                end
                local target=g.target or g.center
                local name=options and options.placeNames and loca(g.handle) or nil
                local item={id="place/"..level.."/"..g.id,kind="places",placeRow=true,visible=true,marker=true,
                    near=PLACE_NEAR,position=copy(target),
                    name=name and h.format("UnexploredPlaceNamed","%s, unexplored place",name)
                        or h.translate("UnexploredPlace","Unexplored place")}
                local goal=placeRegion(target)
                if region and goal and region~=goal and rows then
                    local key=level.."/"..g.id.."/"..tostring(region)
                    local via=h.placeVia[key]
                    if via==nil then
                        -- One search from here for every place (Nav.routesFrom), kept with the
                        -- answers it gave.
                        if not routes then
                            routes=nav.routesFrom and soft(function() return nav.routesFrom(here) end)
                                or function(goal,opts) return nav.routeTo(goal,here,opts) end
                        end
                        local route=routes and soft(function() return routes(target,{uncapped=true}) end)
                        via=route and route.first and {index=route.firstIndex,
                            position={route.first[1],route.first[2],route.first[3]}} or false
                        h.placeVia[key]=via
                    end
                    if via then
                        item.position=copy(via.position); item.entrance=true; item.door=via.index
                        local thing=h.portalThingAt(level,via.index,rows[via.index])
                        item.passage=thing or nil
                        local index=thing and nav.levelIndex and nav.levelIndex()
                        local kind=index and index[thing] and index[thing].kind
                        if thing and kind and h.seen(thing) then item.leads=h.format("PlaceEntranceThing","entrance: %s",kind)
                        else item.leads=h.translate("PlaceEntrance","entrance") end
                    else
                        item.leads=h.translate("PlaceNoWayIn","no known way in")
                    end
                end
                local first=item.door and not name and behind[item.door]
                if first then first.behind=first.behind+1
                else
                    if item.door and not name then item.behind=1; behind[item.door]=item end
                    out[#out+1]=item; h.markers[item.id]=item
                end
            end
        end
        for _,item in pairs(behind) do
            if item.behind>1 then item.name=h.format("UnexploredPlacesBehind","%s unexplored places",item.behind) end
        end
    end
    function h.scan(center,range,actor,options)
        h.scanParts=nil
        -- No list without a fresh answer from the server's sight ("World visibility
        -- unavailable"). Heard three times in the fight of 2026-12-09, each after world ticks of
        -- 160 to 340 ms (the room build) or a change of character: the slow tick's log line says
        -- how old the answer was, to tell a late answer from one never asked for.
        local age=h.time()-h.sightAt
        if age>1.2 then h.scanParts=age<1e6 and string.format("sight %.1f s old",age) or "no sight answer yet"; return nil end
        local watch=h.stopwatch(); local part=watch.part
        local out={}; local surfaces={}; h.surfaces={}; h.markers={}
        for id in pairs(h.visible) do
            local item=h.resolve(id,actor)
            if item and distance(center,item.position)<=range then out[#out+1]=item end
        end
        part("visible")
        -- Doors and ways out are remembered even with "remember seen objects" off (live
        -- 2026-12-01: the door back out of a cave dropped from the scanner once out of sight,
        -- and the party never found it again); a sighted player keeps them on the map.
        local everything=options and options.rememberSeen
        local memory=store("seen")
        local function kept(kind) return REMEMBER[kind] and (everything or kind=="doors" or kind=="exits") end
        if memory then
            -- What is in sight now is what will be remembered: name, kind, place, story mark.
            for _,item in ipairs(out) do
                if kept(item.kind) and item.entity then
                    local old=memory.rows[item.id]
                    if not old or old.name~=item.name or old.kind~=item.kind or type(old.position)~="table"
                        or distance(old.position,item.position)>0.5
                        or old.story~=item.story or old.storyInside~=item.storyInside
                        or old.clutter~=item.clutter then
                        memory.rows[item.id]={name=item.name,kind=item.kind,position=copy(item.position),
                            story=item.story,storyInside=item.storyInside,clutter=item.clutter}
                        memory.dirty=true
                    end
                end
            end
            for id,row in pairs(memory.rows) do
                if not h.visible[id] and kept(row.kind) and type(row.position)=="table" and distance(center,row.position)<=range and onMap(row.position) then
                    -- Re-read the object when the client still holds it; a far one the client has
                    -- unloaded is kept as last seen.
                    local entity=soft(function() return Ext.Entity.Get(id) end)
                    -- One no longer lying in the world is not listed: picked up (in anyone's
                    -- inventory), or taken out of the world by the game (2026-12-08: the windmill's
                    -- rope, taken off stage once used, was still listed "seen earlier" 3 m off). The
                    -- game holds the latter invisible (eoc::InvisibilityComponent), as it holds a trap
                    -- or a buried chest not yet found. Both are read live, not from the kept facts.
                    -- Both are passed over, not forgotten: the memory is the playthrough's, and a
                    -- save loaded from before puts the object back where it lay, "seen earlier" again.
                    local gone=entity~=nil and (component(entity,"Invisibility")~=nil
                        or soft(function() return entity.InventoryMember.Inventory end)~=nil)
                    local item=entity and not gone and record(entity,id,"visible")
                    -- A remembered body that is a living creature again (a save loaded from before
                    -- the fight, 2026-12-05: five enemies remembered as bodies were listed with
                    -- their live place and health, "seen earlier", though out of sight) is a memory
                    -- of a time that is gone: forgotten, never re-read live. Creatures are only
                    -- listed while in sight.
                    if item and not REMEMBER[item.kind] then item=nil end
                    if entity and not item and not gone then memory.rows[id]=nil; memory.dirty=true
                    elseif not gone then
                        item=item or {id=id,name=row.name,kind=row.kind,position=copy(row.position),visible=true,
                            clutter=row.clutter}
                        item.remembered=true; item.marker=true; item.near=3
                        item.story=item.story or row.story; item.storyInside=item.storyInside or row.storyInside
                        -- Out of sight a flame or glow is not seen, as a door's state is not.
                        item.lit,item.glow,item.effect,item.effects,item.switch,item.facing=nil,nil,nil,nil,nil,nil
                        out[#out+1]=item; h.markers[id]=item
                    end
                end
            end
            flush(memory)
        end
        part("remembered")
        if options and options.marks then
            for _,row in ipairs(store("marks").rows) do
                if type(row.position)=="table" and onMap(row.position) then
                    local marker={id=row.id,name=row.name,position=copy(row.position),kind="marks",
                        visible=true,marker=true,mark=true,near=1.5}
                    out[#out+1]=marker; h.markers[marker.id]=marker
                end
            end
        end
        part("marks")
        h.questRows(out,options,actor)
        part("quests")
        -- Unexplored openings come from the game's own fog of war (a11y-world-frontier),
        -- named with the room they open into when it has been seen (WH40KRTAccess).
        for _,opening in ipairs(h.frontier(center,math.huge,actor)) do
            local room=h.roomAt(opening.position)
            local name=h.translate("UnexploredSpace","Unexplored space")
            if room and h.roomCentroidSeen(room) then name=name..", "..h.roomDescription(room) end
            local marker={id=opening.id,position=opening.position,name=name,
                kind="unexplored",visible=true,cells=opening.cells,marker=true}
            out[#out+1]=marker; h.markers[marker.id]=marker
        end
        part("unexplored")
        h.leadToOtherLevels(out,actor,options)
        part("other levels")
        h.unexploredPlaces(out,actor,options)
        part("places")
        -- The exits of the room the cursor is in (WrathAccess/WH40KRTAccess): doors, ladders
        -- and transitions in or beside it, and the gaps to neighbouring rooms that have no
        -- door within 2.5 m. A door or ladder says where it leads.
        local room=h.roomAt(center)
        h.cursorRoom=room
        if room then
            local shroud=h.shroud()
            local function leads(target)
                if not target then return h.translate("LeadsToUnexploredRoom","leads to unexplored room") end
                return h.format("LeadsToRoom","leads to %s",h.roomDescription(target,true))
            end
            local openings={}
            for _,exit in ipairs(h.roomExits(room)) do
                local inside=not shroud or _G.WorldFrontier.explored(shroud,exit.inside[1],exit.inside[3])~=false
                if inside then openings[#openings+1]=exit end
            end
            -- Doors and ways out standing in or next to this room.
            local claimed={}
            for _,item in ipairs(out) do
                if item.kind=="doors" or item.kind=="exits" then
                    local here,beyond=false,nil
                    for i=0,8 do
                        local a,r=i*math.pi/4,i==0 and 0 or 1.5
                        local at=h.roomAt({item.position[1]+math.sin(a)*r,item.position[2],item.position[3]+math.cos(a)*r})
                        if at==room then here=true elseif at and not beyond then beyond=at end
                    end
                    if here then
                        local nearest,gap
                        for n,exit in ipairs(openings) do
                            local d=distance(item.position,exit.position)
                            if d<=2.5 and (not gap or d<gap) then nearest,gap=n,d end
                        end
                        if nearest then claimed[nearest]=true; beyond=openings[nearest].to end
                        item.roomExit=true
                        if item.kind=="doors" or beyond then
                            item.leads=leads(beyond and h.roomCentroidSeen(beyond) and beyond or nil)
                        end
                    end
                end
            end
            for n,exit in ipairs(openings) do
                if not claimed[n] then
                    local target=exit.to and h.roomCentroidSeen(exit.to) and exit.to
                    local name=target and h.format("ExitToRoom","Exit to %s",h.roomDescription(target,true))
                        or h.translate("ExitToUnexploredRoom","Exit to unexplored room")
                    local marker={id=exit.id,position=copy(exit.position),name=name,kind="exits",
                        visible=true,marker=true,roomExit=true}
                    out[#out+1]=marker; h.markers[marker.id]=marker
                end
            end
        end
        part("room exits")
        -- Ways off this island (portals): after the room's own exits, so "the way you came in"
        -- is what the way back says.
        h.portalExits(out,center,range,actor)
        part("portals")
        -- Hazardous surfaces on the seen ground around the cursor (eight bearings).
        for i=0,7 do
            local r=i*math.pi/4; local last=copy(center)
            for d=0.5,math.min(range,20),0.5 do
                local point={center[1]+math.sin(r)*d,last[2],center[3]+math.cos(r)*d}
                local p,key,ground,cloud=api.SampleSurface(point)
                if not p or math.abs(p[2]-last[2])>0.45 then break end
                local seen,fogged=h.surface(point)
                if not seen or fogged then break end
                last=copy(p)
                for _,surfaceType in ipairs({tostring(ground),tostring(cloud)}) do
                    if hazardous[surfaceType] and (not surfaces[surfaceType] or distance(center,p)<surfaces[surfaceType].distance) then
                        local text=h.surfaceName(surfaceType)
                        local entry={id="surface/"..surfaceType,name=text.name or h.translate("HazardousSurface", "Hazardous surface"),
                            description=text.description,kind="hazards",position=copy(p),visible=true,surfaceType=surfaceType,distance=distance(center,p)}
                        surfaces[surfaceType]=entry
                    end
                end
            end
        end
        for _,entry in pairs(surfaces) do out[#out+1]=entry; h.surfaces[entry.id]=entry end
        part("hazards")
        h.scanParts=watch.done()
        return out
    end
    function h.act(actor,point,target,moveOnly)
        if actor.context~=h.scene then return false,h.translate("TargetNoLongerAvailable", "Target no longer available") end
        if _G.GraphHost and _G.GraphHost.blackbox then pcall(_G.GraphHost.blackbox,"world-act",{moveOnly=moveOnly==true,target=target and uuid(target) or nil,x=point[1],y=point[2],z=point[3]}) end
        local ok,detail=api.ActAt(actor.entity,point,target,moveOnly)
        -- The action lands after the walk there: its target is read fresh for a while.
        local targetId=target and uuid(target)
        if ok and targetId then h.freshUntil[targetId]=h.time()+FRESH_AFTER_ACT end
        if ok then h.routesFreshUntil=h.time()+FRESH_AFTER_ACT; h.routes={}; h.forgetReach() end
        h.diagnostic("controller-action",{accepted=ok,reason=detail,moveOnly=moveOnly,target=target and uuid(target),
            actor=actor.id,from=copy(actor.position),to=copy(point)})
        -- The game takes no order while it moves the character itself: a walk sent to the server
        -- (h.walkMove), a fall or a climb. I pressed then said only "Interaction unavailable" four
        -- times on 2026-12-10 while Wyll was still walking; the reason is the walk. The controller
        -- is inactive for more than a walk (a dialogue, a scene, a character the game holds), so
        -- the walk is said only when the character moved just now or a server walk was just sent;
        -- otherwise the plain refusal stands (blindadventurer, review of #29, 2026-12-11).
        local walking=(h.movedAt and h.time()-h.movedAt<WALK_RECENT) or (h.walkSentAt and h.time()-h.walkSentAt<WALK_SENT)
        if not ok and detail=="input controller inactive" and walking then return false,h.translate("StillOnTheWay","Still on the way") end
        return ok,moveOnly and h.translate("MovementUnavailable", "Movement unavailable")
            or h.translate("InteractionUnavailable", "Interaction unavailable")
    end
    -- An interaction (I on an object) goes the way above, ActAt installing the task the game
    -- chooses, with the game's own answer around it, as I has in a fight. Installed is not done
    -- (this file's own words above): on 2026-12-10 lenar stood still for four objects, three
    -- cocoons 2 to 4 m up and a backpack, each said as "Interacting with", and nothing told why.
    -- First the object is hovered as a click would (the combat host's aim override) and the
    -- game's preview read: a refusal with the game's reason is said and nothing installed.
    -- Then, for an object out of reach, h.followAct watches: the character moving or a screen
    -- opening (loot, dialogue, a menu) is the interaction under way; neither within
    -- ACT_WATCH seconds and the game's reason is read again and said, or that nothing happened.
    -- An object within reach changes nothing that can be watched (a lever, a door beside the
    -- character), so it is not followed. The pad keeps the plain way: the game's own target
    -- and preview are the pad's there.
    local ACT_LOOK,ACT_WATCH,ACT_REACH,ACT_MOVED=0.15,1.5,2.5,0.3
    local function gameAnswer(entity,done)
        local combat=_G.WorldUI and _G.WorldUI.combatHost
        if not (entity and combat and combat.hover and combat.preview) or (combat.padMode and combat.padMode()) then done(nil); return end
        combat.hover(entity)
        local at=h.time()
        local function look()
            if h.time()-at<ACT_LOOK then Ext.OnNextTick(look); return end
            local ok,p=pcall(combat.preview)
            done(ok and p or nil)
        end
        Ext.OnNextTick(look)
    end
    local function reasonOf(p)
        return p and type(p.info)=="table" and #p.info>0 and table.concat(p.info,", ") or nil
    end
    -- The preview's "no" is the hovered task's: on an object the character could attack, that
    -- is the default attack (DefaultTargetAction), not the task ActAt installs, and an object
    -- that can be used but not attacked would be refused with the attack's reason. So only a
    -- preview of one of an object's own tasks (CharacterTaskType: use, loot, pick up, talk and
    -- the rest) refuses; any other is logged and the interaction goes ahead.
    local OBJECT_TASKS={ItemUse=true,ItemUseRemotely=true,ItemInteractArea=true,Loot=true,PickUp=true,Dialog=true,
        Lockpick=true,DisarmTrap=true,Pickpocket=true,Listen=true,ClimbTo=true}
    function h.actChecked(actor,point,target,done)
        gameAnswer(target,function(p)
            if p and p.canExecute==false and reasonOf(p) then
                local task=soft(function() return tostring(actor.entity.ClientCharacter.InputController.PreviewTask.TaskType) end)
                if OBJECT_TASKS[task] then
                    h.diagnostic("interaction-refused",{target=uuid(target),task=task,reasons=p.info})
                    done(false,reasonOf(p)); return
                end
                h.diagnostic("interaction-preview-other",{target=uuid(target),task=task,reasons=p.info})
            end
            local ok,why=h.act(actor,point,target,false)
            local far=actor.position and distance(actor.position,point)>ACT_REACH
            if ok and far then h.actWatch={at=h.time(),from=copy(actor.position),target=target,id=uuid(target),actor=actor.id,
                entity=actor.entity,point=copy(point)} end
            done(ok,why)
        end)
    end
    -- Called at the start of every world tick, before any screen check returns.
    function h.followAct(screenOpen,unfocused)
        local w=h.actWatch
        if not w then return end
        local me=h.actor
        local moved=me and me.id==w.actor and me.position and distance(me.position,w.from)>ACT_MOVED
        -- The task the controller runs for it: an object task run without a step is the
        -- interaction done where the character stands, from farther than ACT_REACH when the
        -- object's own reach is longer (blindadventurer, review of #29, 2026-12-11).
        local task=soft(function() local t=w.entity.ClientCharacter.InputController.RunningTask; return t and tostring(t.TaskType) end)
        if task and OBJECT_TASKS[task] then w.ran=task end
        if screenOpen or moved or unfocused or not me or me.id~=w.actor then
            h.actWatch=nil
            h.diagnostic("interaction-outcome",{target=w.id,moved=moved or false,screen=screenOpen or false,
                left=unfocused or (me and me.id~=w.actor) or false,waited=h.time()-w.at})
            return
        end
        if h.time()-w.at<ACT_WATCH then return end
        h.actWatch=nil
        if w.ran and task~=w.ran then
            h.diagnostic("interaction-outcome",{target=w.id,moved=false,inPlace=w.ran,waited=h.time()-w.at})
            return
        end
        gameAnswer(w.target,function(p)
            local reason=reasonOf(p)
            -- The game's preview is for the hover's own action, which need not be the task ActAt
            -- chose: a cocoon 2.5 m up that can be destroyed was previewed as possible with no
            -- reason, and lenar stood still (2026-12-10). With no reason from the game, its
            -- pathfinder is asked for a way to the object, as the scanner asks for reach.
            local way
            if not reason and w.entity and w.point then
                way=h.reaches(w.entity,w.point)
                if not way then
                    local rise=w.point[2]-w.from[2]
                    reason=math.abs(rise)>=1 and h.format(rise>0 and "InteractionNoWayUp" or "InteractionNoWayDown",
                        rise>0 and "No way there, %s m higher" or "No way there, %s m lower",string.format("%.1f",math.abs(rise)))
                        or h.translate("InteractionNoWay","No way there")
                end
            end
            h.diagnostic("interaction-outcome",{target=w.id,moved=false,reasons=p and p.info,canExecute=p and p.canExecute,
                way=way,ran=w.ran,running=task,waited=h.time()-w.at})
            h.speak(reason or h.translate("InteractionNothingHappened","Nothing happened"),true)
        end)
    end
    -- The game's Examine page for the target, through the combat host's aim override as its
    -- menu is, so it opens with an action readied too. The fork's ActAt refuses examination
    -- ("examination action unavailable"), so the inspect keys said only "Inspection unavailable".
    function h.inspect(item)
        local fresh=h.resolve(item.id,h.actor)
        local combat=_G.WorldUI and _G.WorldUI.combatHost
        if not fresh or not fresh.entity or not combat or not combat.examine then return false end
        if _G.GraphHost and _G.GraphHost.blackbox then pcall(_G.GraphHost.blackbox,"world-inspect",{target=fresh.id}) end
        local ok,detail=combat.examine(fresh.entity)
        h.diagnostic("controller-inspect",{accepted=ok,reason=detail,target=fresh.id})
        return ok
    end
    -- The pad's stepped cursor in a fight, named to the game's hover (a11y-combat-host).
    function h.aimPoint(point)
        local combat=_G.WorldUI and _G.WorldUI.combatHost
        if combat and combat.aimPoint then combat.aimPoint(point) end
    end
    -- The game's menu for the review target, through the combat host's aim override.
    function h.contextMenu(item)
        local fresh=h.resolve(item.id,h.actor)
        local combat=_G.WorldUI and _G.WorldUI.combatHost
        if not fresh or not fresh.entity or not combat or not combat.contextMenu then return false end
        local ok,reason=combat.contextMenu(fresh.entity)
        h.diagnostic("context-menu",{accepted=ok,reason=reason,target=fresh.id})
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
        return {plainHud=h.plain,hud=h.hud,pan=h.pan,camera=h.camera,sightReady=h.time()-h.sightAt<=1.2,visibleEntities=count,knownTiles=h.knownCount,scene=h.scene,reason=h.reason,
            terrainMode=h.shroudCache and h.shroudCache.shroud and "game map fog" or h.terrainAvailable==false and "bounded physics visibility" or "observer viewshed",sightRange=h.sightRange,
            rooms=h.roomMap and {count=h.roomMap.count,error=h.roomMap.error,building=h.roomJob~=nil} or {building=h.roomJob~=nil},
            audio={running=running,error=err},action=action,radar=h.radarState and h.radarState.lastPoll
                and {at=h.radarState.lastPoll.at,ms=h.radarState.lastPoll.ms,routes=h.radarState.lastPoll.routes,
                    readings=h.radarState.radar.describe()}}
    end
    return h
end
return M
