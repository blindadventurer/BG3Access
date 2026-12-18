local root=assert(arg[1]); local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local Keys,Core,Audio=module("a11y-world-keys"),module("a11y-world"),module("a11y-world-audio")
local Field=module("a11y-world-field")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function near(a,b) return math.abs(a-b)<0.0001 end
local function fixture(combat,savedConfig)
    local clock,context,queue,held=0,nil,{},{}
    local pad={context=nil,chords={},queue={},enabled=nil,released=0,taps={}}
    local actor={context="A/player",position={0,0,0},entity="player",name="Player",combat=false}
    local spoken,acted,cues,loops,diagnostics={},{},{},{},{}
    local marks={}
    local items={
        {id="door",entity="door",name="Door",kind="doors",position={0,0,2},visible=true,roomExit=true},
        {id="upper",entity="upper",name="Upper",kind="enemies",position={0,6,0},visible=true},
        {id="hidden",name="Hidden",kind="items",position={0,0,1},visible=false},
    }
    local route={reached=true,cost=2,straight=true}; local blocked=false; local saved
    local host={time=function() return clock end,context=function() return actor end,
        diagnostic=function(kind,data) diagnostics[#diagnostics+1]={kind=kind,data=data} end,
        translate=function(key, fallback) return fallback or key end,format=function(_, fallback, ...) return string.format(fallback, ...) end,speak=function(s) spoken[#spoken+1]=s end,
        plural=function(count,_,word) return count.." "..word..(count==1 and "" or "s") end,
        addMark=function(position,label) marks[#marks+1]={id="mark/"..(#marks+1),name="Mark "..(#marks+1)..(label and ", "..label or ""),position=position}; return marks[#marks] end,
        removeMark=function(id) for i,m in ipairs(marks) do if m.id==id then return table.remove(marks,i) end end end,
        loadConfig=function() return savedConfig or {} end,saveConfig=function(c) saved=c end,
        publish=function(c) context=c end,release=function() context=nil;queue={};held={} end,
        padPublish=function(c,chords) pad.context=c; pad.chords=chords end,
        padRelease=function() pad.context=nil; pad.queue={}; pad.released=pad.released+1 end,
        padPoll=function() local e=table.remove(pad.queue,1); if e then return table.unpack(e) end end,
        padEnabled=function(on) pad.enabled=on end,
        padTap=function(button) pad.taps[#pad.taps+1]=button; return true end,
        poll=function() local e=table.remove(queue,1); if e then return table.unpack(e) end end,
        held=function() return held end,scan=function() return items end,
        surface=function(p) if not blocked then return {p[1],p[2]>3 and 6 or 0,p[3]} end end,
        heights=function() return {6,0} end,
        trace=function(a,b) return blocked and a or {b[1],a[2],b[3]} end,
        path=function() return route end,
        resolve=function(id) for _,i in ipairs(items) do if i.id==id and i.visible then return i end end end,
        act=function(a,p,target,move) acted[#acted+1]={position=p,target=target,move=move}; return true end,
        inspect=function() return true end,place=function() return "Place" end,description=function(i) return i.name end,
        cue=function(name,gain,pan,pitch) cues[#cues+1]={name=name,gain=gain,pan=pan,pitch=pitch}; return true end,
        loop=function(slot,name,gain,pan,pitch) loops[slot]={name=name,gain=gain,pan=pan,pitch=pitch}; return true end,
        audioActive=function() end,stopAudio=function() end,tone=function() end}
    function host.keepNorth(enabled) host.north=enabled end
    local nav=Core.new(host,Keys,Audio,combat,Field)
    local f={nav=nav,spoken=spoken,acted=acted,cues=cues,loops=loops,items=items,host=host,diagnostics=diagnostics,pad=pad,marks=marks}
    function f.button(button,modifier)
        if not pad.context then f.tick(0) end
        pad.queue[#pad.queue+1]={pad.context,Keys.padChord(button,modifier)}; f.tick()
    end
    function f.context() return context end
    function f.tick(dt) clock=clock+(dt or 0.02); nav.tick() end
    function f.key(key,mods,repeatEvent)
        if not context then f.tick(0) end
        queue[#queue+1]={context,Keys.chord(key,mods),repeatEvent or false}; f.tick()
    end
    function f.hold(key,mods) held={Keys.chord(key,mods)}; f.tick() end
    function f.unhold() held={}; f.tick() end
    function f.block(value) blocked=value end
    function f.route(value) route=value end
    function f.actor(value) actor=value end
    function f.saved() return saved end
    f.tick(); return f
end
local approach=fixture(); local approachTarget
approach.host.path=function(_,_,_,target)
    approachTarget=target; return {reached=true,cost=1,destination={0,0,1}}
end
approach.key("PAGEDOWN"); approach.key("HOME"); approach.key("BACKSPACE")
check(approachTarget=="door" and #approach.acted==1 and approach.acted[1].position[3]==1
    and approach.acted[1].move and not approach.acted[1].target,
    "walking to an object uses its approach point without activating it")
-- An unexplored opening lies beyond the party's sight, at the edge of the fog. Walking to it
-- (Backspace with the cursor on it) or pressing I on it goes there on the game's path, even
-- though its ground is not yet seen; I never tries to "use" it.
for _,keyName in ipairs({"BACKSPACE","I"}) do
    local fog=fixture()
    fog.items[#fog.items+1]={id="frontier/1:1",name="Unexplored boundary",kind="unexplored",marker=true,position={9,0,0},visible=true}
    fog.block(true)
    -- Unexplored is its own scanner category, the last one: one step back from Everything.
    fog.key("PAGEUP",2)
    check((fog.spoken[#fog.spoken] or ""):find("^Unexplored, Unexplored boundary"),
        "the Unexplored category names itself with its first opening: "..tostring(fog.spoken[#fog.spoken]))
    if keyName=="BACKSPACE" then fog.key("HOME") end
    fog.key(keyName)
    local a=fog.acted[1]
    check(a and a.move and not a.target and a.position[1]==9,
        keyName.." walks to an unexplored opening beyond sight: "..tostring(fog.spoken[#fog.spoken]))
end
-- Delete goes onto a marker's very ground, as Home and Backspace do; I stops within its
-- nearness (the player's wish, 2026-12-12).
for _,keyName in ipairs({"DELETE","I"}) do
    local g=fixture()
    g.items[#g.items+1]={id="frontier/2:2",name="Unexplored boundary",kind="unexplored",marker=true,near=3,position={9,0,0},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id,actor)
        if id=="frontier/2:2" then return {id=id,position={9,0,0},near=3,visible=true} end
        return resolve(id,actor)
    end
    local asked
    g.host.reach=function(_,to,_,_,near) asked={to=to,near=near}
        return {reached=true,cost=9,destination={to[1],to[2],to[3]}} end
    g.key("PAGEUP",2); g.key(keyName)
    if keyName=="DELETE" then
        check(asked and asked.near==nil and asked.to[1]==9,"Delete walks onto the marker's own ground: near "..tostring(asked and asked.near))
    else
        check(asked and asked.near==3,"I keeps the marker's nearness: "..tostring(asked and asked.near))
    end
end
-- A quest target is the game's own map marker: the second category, spoken with its quest and
-- the game's route (length and ladders); I walks to the walkable ground near it.
local quest=fixture(); local questNear
local helmTarget={id="quest/helm",name="Helm",quest="Escape the Nautiloid",kind="quests",
    marker=true,questMarker=true,near=3,position={9,6,0},visible=true}
quest.items[#quest.items+1]={id="questrow/escape",questRow=true,name="Escape the Nautiloid",kind="quests",
    marker=true,visible=true,position={9,6,0},targets={helmTarget}}
local questResolve=quest.host.resolve
quest.host.resolve=function(id) if id==helmTarget.id then return helmTarget end return questResolve(id) end
quest.host.path=function(_,_,_,target,near) questNear=near; return {reached=true,cost=43,ladders=1,destination={8,6,0}} end
quest.key("PAGEDOWN",2)
check((quest.spoken[#quest.spoken] or ""):find("^Quest targets, Escape the Nautiloid. Helm, route 43.0 metres, 1 ladder"),
    "the quest category names the quest, its target and the route: "..tostring(quest.spoken[#quest.spoken]))
quest.key("I")
check(questNear==3 and quest.acted[1] and quest.acted[1].move and quest.acted[1].position[1]==8,
    "I on a quest target walks to the route's end near the marker")
quest.host.path=function() return {reached=false} end
quest.key("PAGEDOWN")
check((quest.spoken[#quest.spoken] or ""):find("no route",1,true),"an unreachable quest target says so: "..tostring(quest.spoken[#quest.spoken]))
-- Category switching: the name and the first object in one utterance; empty ones passed over.
local cats=fixture()
local function said() return cats.spoken[#cats.spoken] or "" end
cats.key("PAGEDOWN",2)
check(said():find("^Characters, Upper, enemies"),"next category names itself with its first object: "..said())
cats.key("PAGEDOWN",2)
check(said():find("^Exits, Door"),"a door is under Exits, not Interactables: "..said())
cats.key("PAGEDOWN",2)
check(said():find("^Everything, "),"empty Items, Hazards and Points of interest are skipped: "..said())
cats.key("PAGEUP",2)
check(said():find("^Exits, Door"),"previous category skips empty ones too: "..said())
cats.key("PAGEDOWN",1)
check(said():find("^all, Door"),"a category with one subcategory stays on it: "..said())
for _,item in ipairs(cats.items) do item.visible=false end
cats.key("PAGEDOWN",2)
check(said():find("No objects in this category",1,true),"with nothing in range the category stays and says so: "..said())
local staleApproach=fixture(); staleApproach.key("PAGEDOWN"); staleApproach.key("HOME")
staleApproach.items[1].visible=false; local staleTarget
staleApproach.host.path=function(_,_,_,target) staleTarget=target; return {reached=false} end
staleApproach.key("BACKSPACE")
check(not staleTarget and #staleApproach.acted==0,"stale objects cannot supply a movement target")
local onlyV=fixture(); onlyV.key("M")
check((onlyV.spoken[#onlyV.spoken] or ""):find("No objects in this category",1,true),"M does not list doors or exits; only V does")
onlyV.key("V"); check(onlyV.nav.selected=="door","V lists the door of the cursor's room")
local f=fixture()
check(f.nav.status().items==2,"hidden objects excluded")
-- Searched-and-empty containers and bodies drop out of the scanner by default; unsearched
-- ones and those still holding loot stay. The setting brings them back.
do
    local loot=fixture()
    for _,item in ipairs({
        {id="emptyChest",name="Chest",kind="containers",contents="empty",position={1,0,0},visible=true},
        {id="newChest",name="Crate",kind="containers",contents="unsearched",position={2,0,0},visible=true},
        {id="fullChest",name="Barrel",kind="containers",position={3,0,0},visible=true},
        {id="emptyBody",name="Imp",kind="corpses",contents="empty",position={4,0,0},visible=true},
    }) do loot.items[#loot.items+1]=item end
    loot.tick(1)
    check(loot.nav.status().items==4,"searched empty chest and body are hidden, the rest remain")
    loot.nav.config.hideLooted=false; loot.tick(1)
    check(loot.nav.status().items==6,"turning the setting off lists searched empty ones again")
    -- Shown, a body with nothing on it says so, so the player knows not to walk there.
    loot.items[#loot.items+1]={id="bareBody",name="Mind flayer",kind="corpses",contents="none",position={0.5,0,0},visible=true}
    loot.tick(1); loot.key("PAGEDOWN")
    check((loot.spoken[#loot.spoken] or ""):find("Mind flayer, corpses, nothing to search",1,true),
        "a body with no inventory is announced as nothing to search")
end
-- Hidden from the lists is not hidden from the world: the pad's target or the cursor resting on
-- a searched, empty body says it is empty (live 2026-12-03: the bare name was all there was).
do
    local loot=fixture()
    loot.items[#loot.items+1]={id="emptyBody",entity="emptyBody",name="Imp",kind="corpses",contents="empty",
        position={0.3,0,0},visible=true}
    loot.tick(1)
    local before=#loot.spoken
    check(loot.nav.describeEntity("emptyBody")==true and #loot.spoken==before+1,
        "the pad's target on a hidden empty body is described, not left to its bare name")
    local said=loot.spoken[#loot.spoken] or ""
    check(said:find("Imp, corpses, empty",1,true) and not said:find(" of ",1,true),
        "it is said empty, with no place in a list it is not in: "..said)
    check(loot.nav.selected~="emptyBody","it does not become the lists' selection")
    loot.key("PAGEDOWN")
    check(not (loot.spoken[#loot.spoken] or ""):find("Imp",1,true),"browsing still passes over it")
end
-- Bodies are listed with containers under Interactables, not under Characters (the player's
-- choice, 2026-12-07). What the setting hides is listed in "searched" there, bodies and
-- containers together, and nowhere else (live 2026-12-07: a looted drow was in no list at all).
-- With the setting off it is in the lists again and "searched" is empty, so stepping the
-- subcategories passes it over.
do
    local loot=fixture()
    for _,item in ipairs({
        {id="emptyChest",name="Chest",kind="containers",contents="empty",position={1,0,0},visible=true},
        {id="emptyBody",name="Drow",kind="corpses",contents="empty",position={2,0,0},visible=true},
        {id="bareBody",name="Mind flayer",kind="corpses",contents="none",position={3,0,0},visible=true},
        {id="newBody",name="Goblin",kind="corpses",contents="unsearched",position={4,0,0},visible=true},
    }) do loot.items[#loot.items+1]=item end
    local function view(category,sub)
        loot.nav.category,loot.nav.subcategory=category,sub; loot.tick(1)
        local ids={}; for _,item in ipairs(loot.nav.view) do ids[item.id]=true end
        return ids
    end
    check(not view(4,1).newBody,"Characters no longer list bodies")
    check(view(5,1).newBody and view(5,3).newBody and not view(5,3).emptyBody,
        "Interactables and their corpses list the body still to search")
    local searched=view(5,6)
    check(searched.emptyBody and searched.bareBody and searched.emptyChest and not searched.newBody,
        "Interactables, searched lists the emptied bodies and chest together")
    check(not view(1,1).emptyBody and not view(5,2).emptyChest,"they stay out of Everything and containers")
    loot.nav.category,loot.nav.subcategory=5,5; loot.tick(1); loot.key("PAGEDOWN",1)
    local said=loot.spoken[#loot.spoken] or ""
    check(said:find("^searched, Chest, containers, empty") and said:find("1 of 3",1,true),
        "the subcategory names itself, then the nearest with its place: "..said)
    check(loot.nav.selected=="emptyChest","a searched one can be the selection, so I walks to it")
    loot.nav.config.hideLooted=false
    check(view(5,3).emptyBody and not next(view(5,6)),"with the setting off they are back and searched is empty")
    loot.nav.category,loot.nav.subcategory=5,5; loot.tick(1); loot.key("PAGEDOWN",1)
    check(not (loot.spoken[#loot.spoken] or ""):find("^searched"),"and stepping the subcategories passes searched over")
end
-- Furniture and tableware (the host's clutter mark) are out of every list, Everything too, and
-- listed in their own subcategory; a story mark or the game's map marker keeps one in the lists.
-- They stay in the scanner: the game's own target still describes one. The setting lists them
-- everywhere again, and their subcategories keep them.
do
    local room=fixture()
    for _,item in ipairs({
        {id="chair",entity="chair",name="Rickety Chair",kind="objects",clutter="furniture",position={1,0,0},visible=true},
        {id="fork",name="Fork",kind="items",clutter="tableware",position={2,0,0},visible=true},
        {id="altar",name="Altar",kind="objects",clutter="furniture",story=true,position={3,0,0},visible=true},
        {id="statue",name="Statue",kind="objects",clutter="furniture",poi=true,position={4,0,0},visible=true},
        {id="lever",name="Lever",kind="objects",position={5,0,0},visible=true},
    }) do room.items[#room.items+1]=item end
    local function view(category,sub)
        room.nav.category,room.nav.subcategory=category,sub; room.tick(1)
        local ids={}; for _,item in ipairs(room.nav.view) do ids[item.id]=true end
        return ids
    end
    local everything=view(1,1)
    check(not everything.chair and not everything.fork and everything.altar and everything.statue and everything.lever,
        "Everything leaves out chair and fork, keeps the story, marked and lever")
    local objects=view(5,1)
    check(not objects.chair and objects.lever,"Interactables leave out the chair")
    local furniture=view(5,5)
    check(furniture.chair and furniture.altar and not furniture.lever and not furniture.fork,"the furniture subcategory lists furniture alone")
    local tableware=view(7,3)
    check(tableware.fork and not tableware.chair,"the tableware subcategory lists the fork")
    check(room.nav.describeEntity("chair")==true,"the pad's target on a set-aside chair is described")
    room.nav.config.hideFurnishings=false
    check(view(1,1).chair and view(7,1).fork,"turning the setting off lists them everywhere again")
    check(view(5,5).chair,"and their subcategory keeps them")
end
-- A story item in sight says so, unless the setting is off. A body holding one does not: what
-- is inside stays unknown until searched (no-spoilers rule, 2026-11-30).
do
    local story=fixture()
    story.items[#story.items+1]={id="thrall",name="Dead Thrall",kind="corpses",contents="unsearched",
        storyInside=true,position={0.5,0,0},visible=true}
    story.items[#story.items+1]={id="idol",name="Idol",kind="items",story=true,position={0.6,0,0},visible=true}
    story.tick(1); story.key("PAGEDOWN")
    local said=story.spoken[#story.spoken] or ""
    check(said:find("Dead Thrall, corpses, not searched",1,true) and not said:find("story item",1,true),
        "a body holding a story item does not tell what is inside: "..said)
    story.key("PAGEDOWN")
    check((story.spoken[#story.spoken] or ""):find("Idol, items, story item",1,true),
        "a story item in sight is marked: "..tostring(story.spoken[#story.spoken]))
    story.nav.config.questHelp="off"; story.key("PAGEUP"); story.key("PAGEDOWN")
    check(not (story.spoken[#story.spoken] or ""):find("story item",1,true),"the quest helper off turns story-item hints off")
end
-- What an object shows, said after its name (2026-12-08): one door word (open, else locked, else
-- closed); a lever's position, a glow, a named effect and the facing of a moved object; a flame
-- only with the lights setting on.
do
    local shown=fixture()
    shown.items[#shown.items+1]={id="gate",name="Gate",kind="doors",closed=true,locked=true,position={0.5,0,0},visible=true}
    shown.items[#shown.items+1]={id="lever",name="Lever",kind="objects",switch="on",lit=true,glow=true,
        effects={"Force Curtain"},facing="east",position={0.6,0,0},visible=true}
    shown.tick(1); shown.key("PAGEDOWN")
    local said=shown.spoken[#shown.spoken] or ""
    check(said:find("Gate, doors, locked",1,true) and not said:find("closed",1,true),"a locked door says locked alone: "..said)
    shown.key("PAGEDOWN"); said=shown.spoken[#shown.spoken] or ""
    check(said:find("Lever, objects, on, Force Curtain, glowing, facing east",1,true) and not said:find("lit",1,true),
        "a lever says its position, effects and facing, and no flame with the setting off: "..said)
    shown.nav.config.sayLit=true; shown.key("PAGEUP"); shown.key("PAGEDOWN"); said=shown.spoken[#shown.spoken] or ""
    check(said:find("Lever, objects, on, lit, Force Curtain",1,true),"with the setting on a flame is said: "..said)
end
-- Quest targets: one row per quest, followed first; its targets are stepped inside the row.
do
    local q=fixture()
    local helm={id="quest/helm",name="Helm",kind="quests",questMarker=true,marker=true,near=3,position={0,0,30},visible=true}
    local rune={id="trigger/rune",name="Dead Thrall",kind="quests",act="search",body=true,
        questMarker=true,marker=true,near=3,position={5,0,0},visible=true}
    local captive={id="quest/captive",name="Captive",kind="quests",questMarker=true,marker=true,near=3,position={0,0,8},visible=true}
    q.items[#q.items+1]={id="questrow/escape",questRow=true,questId="ESC",name="Escape the Nautiloid",objective="Reach the helm",
        main=true,rank=10,kind="quests",marker=true,visible=true,position={0,0,30},targets={helm}}
    q.items[#q.items+1]={id="questrow/rescue",questRow=true,questId="RES",name="Rescue the captive",objective="Free her",
        followed=true,main=true,rank=10,kind="quests",marker=true,visible=true,position={5,0,0},targets={rune,captive}}
    local follows={}
    q.host.setFollowed=function(id,on) follows[#follows+1]={id=id,on=on}; return on end
    local resolve=q.host.resolve
    q.host.resolve=function(id)
        for _,t in ipairs({helm,rune,captive}) do if t.id==id then return t end end
        return resolve(id)
    end
    q.tick(1); q.key("PAGEDOWN",2)
    local said=q.spoken[#q.spoken] or ""
    check(said:find("Quest targets, followed, Rescue the captive, Free her. Dead Thrall, search",1,true)
        and said:find("target 1 of 2",1,true) and said:find("1 of 2",1,true),
        "the followed quest comes first and its row says the objective and the first target: "..said)
    check(not said:find("Helm",1,true),"the quest's row says only its own targets")
    q.key("PAGEDOWN",1)
    said=q.spoken[#q.spoken] or ""
    check(said:find("^Captive")==1 and said:find("target 2 of 2",1,true),"Shift+Page Down steps to the quest's next target: "..said)
    q.route({reached=true,cost=8,destination={0,0,7}})
    q.key("I")
    check(#q.acted==1 and q.acted[1].move and q.acted[1].position[3]==7,"interacting with a quest row walks to its chosen target")
    -- Home puts the cursor where the game's route ends, the nearest point the party can reach.
    q.route({reached=true,cost=5,destination={0,0,5}})
    q.key("HOME")
    said=q.spoken[#q.spoken] or ""
    check(said:find("Cursor on Captive, nearest reachable point, 3.0 metres from it",1,true),
        "the cursor goes to the nearest reachable point of a quest target: "..said)
    q.key("BACKSPACE")
    check(#q.acted==2 and q.acted[2].move and q.acted[2].position[3]==5,"and Backspace walks the party there")
    q.key("PAGEDOWN")
    said=q.spoken[#q.spoken] or ""
    check(said:find("Escape the Nautiloid, Reach the helm. Helm",1,true) and said:find("2 of 2",1,true),
        "Page Down moves to the next quest: "..said)
    q.key("F",3)
    check(follows[1] and follows[1].id=="ESC" and follows[1].on==true
        and (q.spoken[#q.spoken] or ""):find("Following: Escape the Nautiloid",1,true),"Ctrl+Shift+F follows the selected quest")
    local all=fixture(); all.items[#all.items+1]=q.items[#q.items]; all.tick(1); all.key("PAGEDOWN")
    check(not (all.spoken[#all.spoken] or ""):find("Rescue",1,true),"a quest row is not listed under Everything")
end
-- A config saved with story hints off before the helper existed starts with the helper off.
do
    local old=fixture(nil,{storyHints=false})
    check(old.nav.config.questHelp=="off","old story-hints-off becomes quest helper off")
    check(fixture(nil,{questHelp="bogus"}).nav.config.questHelp=="hints","an unknown helper level falls back to hints")
end
-- Remembered objects say so; marks are placed at the cursor, named after what is there, and
-- removed again from the Marks category. Both follow their settings.
do
    local seen=fixture()
    seen.items[#seen.items+1]={id="crate",entity="crate",name="Crate",kind="containers",remembered=true,marker=true,
        near=3,position={0.5,0,0},visible=true}
    seen.tick(1); seen.key("PAGEDOWN")
    check((seen.spoken[#seen.spoken] or ""):find("Crate, containers, seen earlier",1,true),
        "a remembered object is announced as seen earlier: "..tostring(seen.spoken[#seen.spoken]))
    local m=fixture()
    m.key("B",3)
    check(#m.marks==1 and (m.spoken[#m.spoken] or ""):find("^Mark placed: Mark 1"),
        "Ctrl+Shift+B places a mark at the cursor: "..tostring(m.spoken[#m.spoken]))
    m.items[#m.items+1]={id=m.marks[1].id,name=m.marks[1].name,kind="marks",mark=true,marker=true,near=1.5,position={0,0,0},visible=true}
    m.tick(1); m.key("PAGEDOWN",2)
    check(m.nav.selected==m.marks[1].id,"the Marks category lists the mark")
    m.key("B",3)
    check(#m.marks==0 and (m.spoken[#m.spoken] or ""):find("^Mark removed"),"Ctrl+Shift+B on a selected mark removes it")
    m.nav.config.marks=false; m.key("B",3)
    check(#m.marks==0 and (m.spoken[#m.spoken] or ""):find("off",1,true),"with marks off no mark is placed")
end
local marker=fixture(); marker.items[1].poi=true; marker.key("B")
check(marker.nav.selected=="door","visible map marker remains a point of interest and an interactable")
f.key("PAGEDOWN"); check(f.nav.selected=="door" and f.nav.cursor[3]==0,"review cursor does not move exploration cursor")
f.key("HOME"); check(f.nav.cursor[3]==2,"explicit transfer moves exploration cursor")
f.key("PERIOD"); check(f.nav.selected=="upper" and f.spoken[#f.spoken]:find("above 6.0",1,true),"overlapping floor is spoken as above")
f.key("C"); f.key("COMMA",2); check(f.nav.cursor[2]==6,"Ctrl comma moves up a floor")
f.route({reached=false,cost=0}); f.key("BACKSPACE"); check(#f.acted==0,"partial path never dispatches movement on another floor")
f.key("PERIOD",2); check(f.nav.cursor[2]==0,"Ctrl period moves down a floor")
f.route({reached=true,cost=2}); f.key("BACKSPACE"); check(#f.acted==1 and f.acted[1].move,"complete path dispatches explicit movement")
f.key("V"); f.items[1].visible=false; f.key("I"); check(#f.acted==1,"stale target rechecked before interaction")
f.items[1].visible=true; f.key("V"); f.key("I"); f.key("I",0,true); check(#f.acted==2,"activation repeat does not repeat action")
f.key("C"); f.hold("W"); check(f.nav.cursor[3]>0 and near(f.nav.cursor[3],f.nav.config.speed*0.02),"continuous cursor uses seconds and metres")
f.block(true); local z=f.nav.cursor[3]; f.tick(); check(near(f.nav.cursor[3],z),"continuous cursor stops at blocked ground")
check(f.diagnostics[#f.diagnostics].kind=="cursor-movement" and f.diagnostics[#f.diagnostics].data.detail.outcome=="blocked"
    and f.diagnostics[#f.diagnostics].data.detail.held.forward,"diagnostics distinguish a held key blocked by terrain from missing input")
local recorded=f.diagnostics[#f.diagnostics].data.state.cursor
f.unhold(); f.block(false); f.key("C"); f.hold("W",1); check(near(f.nav.cursor[3],1.524),"secondary cursor moves a five-foot step")
check(recorded[3]==z,"later cursor changes cannot rewrite the recorded blocked position")
local tap=fixture(); tap.key("W")
check(tap.nav.cursor[3]>0,"movement press and release between ticks still advances the cursor once")
local tappedZ=tap.nav.cursor[3]; tap.tick()
check(tap.nav.cursor[3]==tappedZ,"released movement taps do not continue moving on later ticks")
f.tick(0.02); check(near(f.nav.cursor[3],1.524),"held step respects initial repeat delay")
f.unhold(); f.key("O",3); f.key("C"); f.block(true); f.hold("W"); check(near(f.nav.cursor[3],1.524),"grid cursor may inspect blocked cells")
f.unhold(); f.key("BACKSPACE"); check(#f.acted==2,"blocked grid cell cannot move actor")
f.key("COMMA",2); check(f.nav.cursor[2]==0,"cannot switch to unseen or blocked floor")
f.block(false); f.key("COMMA",2); check(f.nav.cursor[2]==6,"floor browsing works in step overlay")
f.key("M",3); local before=f.nav.cursor[3]; f.hold("W"); check(f.nav.cursor[3]==before,"settings do not move world cursor")
f.unhold(); check(f.spoken[#f.spoken]=="Navigation, 1 of 3","Ctrl+Shift+M opens the mod settings on their pages")
f.key("RETURN"); check(f.spoken[#f.spoken]:find("^Primary cursor mode, continuous, 1 of "),"Enter opens a page")
f.key("RIGHT"); check(f.saved() and f.nav.config.primary=="steps","settings persist")
f.key("ESCAPE"); check(f.nav.menu and f.spoken[#f.spoken]=="Navigation, 1 of 3","Escape goes back to the pages")
-- The glossary: Enter plays its sound after half a second, the menu still open.
f.key("END"); f.key("RETURN"); check(f.spoken[#f.spoken]:find("^Enemy, 1 of "),"the audio glossary names each sound")
local heard=#f.cues; f.key("RETURN"); f.tick(0.3)
check(#f.cues==heard,"its sound waits after Enter")
f.tick(0.3); check(#f.cues==heard+1 and f.cues[#f.cues].name=="units-enemy","then plays")
-- The keys page names the device in use, as the key list does (issue #50): in the game's pad
-- mode it is "Controller bindings", the stick and face buttons first, then each action with
-- every chord that runs it, read only.
f.host.padMode=function() return true end
f.key("ESCAPE"); f.key("UP")
check(f.spoken[#f.spoken]:find("^Controller bindings, 2 of 3"),"in pad mode the keys page is the pad's: "..f.spoken[#f.spoken])
f.key("RETURN")
check(f.spoken[#f.spoken]:find("^Left stick, walk, 1 of "),"it lists the pad's chords: "..f.spoken[#f.spoken])
local padRows=f.nav.settings.rows("padKeys")
local function padRow(id) for _,row in ipairs(padRows) do if row.padKey==id then return row end end end
check(padRow("settings") and f.nav.settings.value(padRow("settings"))=="B + Menu button","each action names its chord")
check(padRow("describe") and f.nav.settings.value(padRow("describe")):find(", ",1,true),"an action on two chords names both")
check(padRow("flick") and padRow("tapDPAD_UP") and padRow("reader"),"the flick, the game's buttons under B and the screens' chords are listed")
check(not padRow("forward") and not padRows[#padRows].resetKeys,"and none of the keyboard's keys")
local said=#f.spoken; f.key("RETURN"); f.key("RIGHT")
check(#f.spoken==said,"a chord's row changes nothing")
f.host.padMode=nil
f.key("ESCAPE")
check(f.spoken[#f.spoken]:find("^Key bindings, 2 of 3"),"on the keyboard it is the keyboard's page again: "..f.spoken[#f.spoken])
f.key("RETURN")
check(f.spoken[#f.spoken]:find("^Navigation focus, Ctrl%+Shift%+A, 1 of "),"Key bindings lists the world keys: "..f.spoken[#f.spoken])
-- The device is asked as the page opens (review of #51): the game going into its pad mode on
-- the keyboard's last row left the menu's index past the pad's shorter page, and Right raised.
local keyboardRows=#f.nav.settings.rows("keys")
f.key("END"); f.host.padMode=function() return true end
f.key("RIGHT"); f.key("UP"); f.key("DOWN")
check(f.spoken[#f.spoken]==string.format("Restore default keys, %d of %d",keyboardRows,keyboardRows),
    "an open page keeps its rows when the device changes: "..f.spoken[#f.spoken])
f.host.padMode=nil
f.key("RETURN"); check(f.nav.config.primary=="steps","the keys' reset leaves the settings alone")
f.key("ESCAPE"); f.key("ESCAPE"); check(not f.nav.menu and f.spoken[#f.spoken]=="Mod settings closed","escape closes settings")
f.key("A",3); f.hold("W"); check(not f.nav.enabled and f.nav.cursor[3]==before,"navigation focus off yields movement")
f.unhold(); f.key("A",3); check(f.nav.enabled,"focus can be restored")
f.actor(nil); f.tick(); check(not f.nav.status().active,"menu/loading/no actor releases world ownership")
local list,map=Keys.build(); check(list and map and not map[Keys.chord("SPACE")],"Space keeps vanilla gameplay semantics")
check(not Keys.build({move={Keys.chord("RETURN")}}),"conflicting binding rejected")
-- The pad's own target (the game's d-pad cycle) is said with the keyboard's period line.
do
    -- Period's line, with the kind: the game's d-pad cycle mixes kinds, period's list does not.
    -- Without period's place in the list: the game picked it, nobody stepped through a category.
    local kb=fixture(); kb.key("PERIOD"); local periodLine=kb.spoken[#kb.spoken]
    local keyboardLine=periodLine:gsub("^Upper, ","Upper, enemies, "):gsub(", %d+ of %d+$","")
    check(keyboardLine~=periodLine:gsub("^Upper, ","Upper, enemies, "),"period's line counts its place: "..periodLine)
    local p=fixture(); local before=#p.spoken
    check(p.nav.describeEntity("upper")==true and p.spoken[#p.spoken]==keyboardLine and #p.spoken==before+1,
        "the pad's target is said as period says it, with its kind and no place: "..tostring(p.spoken[#p.spoken]).." / "..tostring(keyboardLine))
    check(p.nav.selected=="upper","the pad's target becomes the scanner's selection")
    check(p.nav.describeEntity("nobody")==false,"a target the host cannot read at all is left to the caller")
    -- One the scanner does not hold (another of the party sees it, 2026-12-04: far enemies by
    -- name alone) is said whole from the creature, with its kind, and aimed for the one preview.
    local reviewed={}
    local far=fixture({review=function(item) reviewed[#reviewed+1]=item.id end,action=function() return false end})
    far.host.targetItem=function(e)
        if e~="far" then return nil end
        return {id="far",entity="far",name="Barton",kind="enemies",position={0,0,20},visible=true,health="13 of 18"}
    end
    local farBefore=#far.spoken
    check(far.nav.describeEntity("far")==true and #far.spoken==farBefore+1,"a target outside the scanner is said once")
    local farLine=far.spoken[#far.spoken] or ""
    check(farLine:find("^Barton, enemies, ")~=nil and farLine:find("20.0 metres",1,true)~=nil and farLine:find("13 of 18",1,true)~=nil
        and farLine:find("health 13 of 18$")~=nil,"with kind, place and health, and no place in a list: "..farLine)
    check(#reviewed==1 and reviewed[1]=="far","and handed to the fight once, for its preview")
    -- The world layer itself follows the game's target on the pad (actor.target), once per target.
    local t=fixture(); t.host.entityName=function(e) return "Name of "..tostring(e) end
    local function target(id) t.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,target=id}) end
    target(nil); t.tick(); local count=#t.spoken
    target("upper"); t.tick()
    check(#t.spoken==count+1 and t.spoken[#t.spoken]==keyboardLine,"a new d-pad target is said with the period line: "..tostring(t.spoken[#t.spoken]))
    t.tick(); t.tick(0.5)
    check(#t.spoken==count+1,"a target that stays is not said again")
    target("nobody"); t.tick()
    check(t.spoken[#t.spoken]=="Name of nobody","a target the scanner does not hold is named by the game")
    target(nil); t.tick(); target("nobody"); t.tick()
    check(t.spoken[#t.spoken]=="Name of nobody" and #t.spoken==count+3,"the same target after none is said again")
    -- Walking with the left stick out of a fight, the party following: a new target is named
    -- without its earcon; standing still, or a fight's cursor, keeps it (2026-12-07).
    local w=fixture()
    local function reviews() local k=0; for _,c in ipairs(w.cues) do if c.name:find("^review_") then k=k+1 end end; return k end
    local function walk(fields)
        local a={context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false}
        for k,v in pairs(fields) do a[k]=v end
        w.actor(a)
    end
    walk({}); w.tick(); local cuesBefore,saidBefore=reviews(),#w.spoken
    walk({stick=true,target="upper"}); w.tick()
    check(#w.spoken==saidBefore+1 and reviews()==cuesBefore,"walking with the stick, the new target is said without its earcon")
    walk({target="upper"}); w.tick(1)
    walk({target="door",position={0,0,0.5}}); w.tick()
    check(#w.spoken==saidBefore+2 and reviews()==cuesBefore,"the character still on its way counts as walking")
    w.tick(1); w.tick(); walk({target="upper",position={0,0,0.5}}); w.tick()
    check(#w.spoken==saidBefore+3 and reviews()==cuesBefore+1,"standing still, the target's earcon is back")
    walk({stick=true,aim={0,0,4},target="door",position={0,0,0.5}}); w.tick()
    check(reviews()==cuesBefore+2,"a panned camera searching with the stick keeps the earcon")
    walk({stick=true,combat=true,target="upper",position={0,0,0.5}}); w.tick()
    check(reviews()==cuesBefore+3,"so does a fight's cursor")
    -- Previous or next target (d-pad left, right) is said once: by the game's target change
    -- when its cycle holds more than one, on the press itself when it cannot change (2026-12-04:
    -- every name was heard twice, the old one on the press, the new one a few frames later).
    local c=fixture(); c.host.entityName=function(e) return "Name of "..tostring(e) end
    local serial,button=0,nil
    c.host.padNavPress=function() return serial,button end
    local function pad(fields)
        local a={context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,armed="Mage Armour"}
        for k,v in pairs(fields) do a[k]=v end
        c.actor(a)
    end
    local function press(b) serial,button=serial+1,b end
    -- A cycle of one (Mage Armour by Gale, only hovered) says its one target on the press.
    pad({hovered="upper",selectable=1}); c.tick(); local said=#c.spoken
    press("DPadRight"); c.tick()
    check(#c.spoken==said+1 and c.spoken[#c.spoken]==keyboardLine,"a cycle of one says its one target on the press: "..tostring(c.spoken[#c.spoken]))
    c.tick(); c.tick()
    check(#c.spoken==said+1,"and only once")
    pad({selectable=0}); press("DPadLeft"); c.tick()
    check(c.spoken[#c.spoken]=="No target","an empty cycle says so: "..tostring(c.spoken[#c.spoken]))
    -- A cycle of several: nothing on the press, the new target when the game moves to it.
    pad({target="upper",selectable=6}); c.tick(); said=#c.spoken
    press("DPadRight"); c.tick(); c.tick()
    check(#c.spoken==said,"in a cycle of several the press says nothing while the game's target stays")
    pad({target="nobody",selectable=6}); c.tick(); c.tick()
    check(#c.spoken==said+1 and c.spoken[#c.spoken]=="Name of nobody","the game's new target is said once: "..tostring(c.spoken[#c.spoken]))
    said=#c.spoken
    press("DPadDown"); c.tick(); c.tick()
    check(#c.spoken==said,"d-pad down (the game's examine) is no step of the cycle")
    pad({target="upper",armed=false}); c.tick(); said=#c.spoken; press("DPadRight"); c.tick(); c.tick()
    check(#c.spoken==said,"with nothing readied the d-pad is not the target cycle")
    -- The game's A with an action readied asks the fight for the game's refusal, but not the A
    -- that picked the action on the radial (it aims at the character itself).
    local confirms=0
    local p=fixture({action=function() return false end,padConfirm=function() confirms=confirms+1 end})
    local function padA(fields)
        local a={context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,armed="Charge"}
        for k,v in pairs(fields) do a[k]=v end
        p.actor(a); p.tick()
    end
    padA({radials=true,confirm=true}); padA({confirm=true})
    check(confirms==0,"the A that picks the action on the radial asks nothing")
    padA({}); padA({confirm=true})
    check(confirms==1,"the A on a target with the action readied asks for the game's refusal")
    local kb2=fixture(); local n2=#kb2.spoken
    kb2.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,target="upper"}); kb2.tick()
    check(#kb2.spoken==n2,"on the keyboard the game's target is not followed")
end
local a=fixture(); a.key("PERIOD"); check(a.cues[#a.cues].name=="review_straight","reachable route plays original review cue")
check(a.cues[#a.cues].pitch>1 and a.cues[#a.cues].gain<0.6,"sonar height and full 3D distance affect audio")
a.route({reached=false}); a.key("SEMICOLON"); check(a.cues[#a.cues].name=="review_unreachable","failed route plays unreachable cue")
check(a.loops[0].name=="walltones/1/north" and a.loops[4]==nil,"original wall assets selected, and no slope loop on level ground")
check(a.host.north==true,"the camera is kept facing north by default")
a.nav.config.northUp=false; a.nav.tick(); check(a.host.north==false,"northUp false lets the camera turn")
local wall=fixture(); wall.nav.config.walls="moving"; wall.block(true); wall.hold("W")
wall.tick(0.1)
check(wall.loops[0].gain>0,"while-moving wall tones remain audible when a held movement key hits a wall")
wall.unhold(); check(wall.loops[0].gain==0,"while-moving wall tones stop after movement input is released")
wall.host.wallTrace=function() return nil end; wall.hold("W"); wall.tick(0.1)
check(wall.loops[0].gain==0,"visibility boundaries do not masquerade as physical walls")
-- The party walks with the player: the sonar leaves it out unless the scanner is on Characters,
-- and leaves the player's own character out always. A party member is said by name alone, and
-- no entry repeats the kind its list is made of.
local party=fixture()
party.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,id="me"})
party.items[#party.items+1]={id="me",entity="player",name="Player",kind="allies",party=true,position={0,0,0},visible=true}
party.items[#party.items+1]={id="gale",entity="gale",name="Gale",kind="allies",party=true,position={3,0,0},visible=true}
local function allyPings(seconds)
    local from=#party.cues
    for _=1,math.floor(seconds/0.04) do party.tick(0.04) end
    local count=0
    for i=from+1,#party.cues do if party.cues[i].name=="units-ally" then count=count+1 end end
    return count
end
check(allyPings(3)==0,"the sonar leaves the party out outside Characters")
-- Gliding the cursor (keys or the pad's stick) over the party is as quiet as the sonar
-- (heard 2026-12-04): no enter sound for the player or a companion outside Characters.
local function enterCues(key)
    local from=#party.cues
    party.hold(key); for _=1,20 do party.tick(0.04) end; party.unhold()
    local count=0
    for i=from+1,#party.cues do if party.cues[i].name=="object_enter" then count=count+1 end end
    return count
end
check(enterCues("D")==0,"the cursor passes over the party without a sound outside Characters")
party.key("PAGEDOWN",2)
check(party.spoken[#party.spoken]:find("^Characters, ")~=nil,"the scanner is on Characters: "..tostring(party.spoken[#party.spoken]))
local heard={}; for _=1,3 do party.key("PAGEDOWN"); heard[#heard+1]=party.spoken[#party.spoken] end
local all=table.concat(heard," / ")
check(all:find("Gale, ",1,true)~=nil and all:find("allies",1,true)==nil,"a party member is said without allies: "..all)
check(all:find("Upper, enemies",1,true)~=nil,"others keep their kind in Characters, all: "..all)
check(allyPings(3)>0,"on Characters the sonar plays the party")
check(enterCues("A")>0,"on Characters the cursor sounds over a companion again")
party.items[#party.items]=nil; party.tick(0.5)
check(allyPings(3)==0,"the player's own character never pings")
party.key("PAGEDOWN",1)
check(party.spoken[#party.spoken]:find("Upper",1,true)~=nil and party.spoken[#party.spoken]:find("Upper, enemies",1,true)==nil,
    "the enemies subcategory does not repeat enemies: "..tostring(party.spoken[#party.spoken]))
-- The change-only radar is the fourth wall-tone mode (a11y-world-radar, tests/world-radar.lua).
local modes=fixture(); local heard={}
for _=1,4 do modes.key("F1",3); heard[#heard+1]=modes.nav.config.walls end
check(table.concat(heard,",")=="off,moving,changes,continuous","Ctrl+Shift+F1 turns continuous off in one press and passes changes on the way back")
check(modes.spoken[#modes.spoken-1]=="Wall tones, changes","the changes mode is announced")
-- The radar is asked while the cursor moves and for half a second after, then not until it
-- moves again (2026-12-07, the d-pad lag).
do
    local still=fixture(); local polls=0
    still.nav.config.walls="changes"
    still.host.radar=function() polls=polls+1; return {} end
    still.tick(0.1); still.tick(0.1)
    local early=polls
    for _=1,10 do still.tick(0.1) end
    local rested=polls
    for _=1,10 do still.tick(0.1) end
    check(early>0 and rested>early and polls==rested,"a resting cursor stops the radar's polls: "..early..", "..rested..", "..polls)
    still.nav.cursor={still.nav.cursor[1]+1,still.nav.cursor[2],still.nav.cursor[3]}; still.tick(0.1)
    check(polls>rested,"and a moved cursor asks again")
end
local sonar=fixture(); local sonarHeard={}
for _=1,3 do sonar.key("F2",3); sonarHeard[#sonarHeard+1]=sonar.nav.config.sonar end
check(table.concat(sonarHeard,",")=="off,moving,continuous","the sonar cycle has no changes mode")
-- A slide is heard on the wall's side, stuck is not (2026-12-08): the stick held while the walk
-- goes more than 25 degrees off the push, two quarter-second samples in a row; a turning stick
-- or a single sample says nothing.
do
    local function walk(steps)
        local f=fixture(); local lines={}
        f.nav.config.walls="changes"
        f.host.radar=function() return {} end
        f.host.radarLog=function(line) lines[#lines+1]=line end
        local x,z,stick=0,0,{1,0}
        f.host.stick=function() return stick[1],stick[2],true end
        local heard={}
        for _,step in ipairs(steps) do
            stick=step.stick; x,z=x+step.dx,z+step.dz
            f.actor({context="A/player",position={x,0,z},entity="player",name="Player",combat=false})
            f.tick(0.25); f.tick(0.02)
            for slot=0,3 do
                local l=f.loops[slot]
                if l and l.gain>0 then heard[#heard+1]=l.name end
            end
        end
        return heard,lines
    end
    -- Pushed east, the walk bends north-east: the wall stands east, the right wall tone sounds.
    local east={}; for k=1,4 do east[k]={stick={1,0},dx=0.4,dz=0.7} end
    local heard,lines=walk(east)
    check(#heard>0 and heard[1]=="walltones/1/east","a held slide plays the wall tone on the wall's side: "..table.concat(heard,","))
    check(lines[#lines]:find(": slide, heard right",1,true)~=nil,"and the walk line says so: "..tostring(lines[#lines]))
    -- The same bend with the stick swinging 30 degrees each sample is the character still turning.
    local turning={}
    for k=1,4 do local a=math.rad(k%2==0 and 90 or 120); turning[k]={stick={math.sin(a),-math.cos(a)},dx=0.4,dz=0.7} end
    heard=walk(turning)
    check(#heard==0,"a turning stick is no slide: "..table.concat(heard,","))
    -- One sample off the push alone is no slide.
    heard=walk({{stick={1,0},dx=0.7,dz=0},{stick={1,0},dx=0.4,dz=0.7},{stick={1,0},dx=0.7,dz=0}})
    check(#heard==0,"a single sample off the push says nothing: "..table.concat(heard,","))
    -- Stuck stays silent.
    heard=walk({{stick={1,0},dx=0,dz=0},{stick={1,0},dx=0,dz=0},{stick={1,0},dx=0,dz=0}})
    check(#heard==0,"stuck plays nothing")
end
local Fixture=assert(loadfile(root.."/tests/localization-fixture.lua"))()
local ru=Fixture.read(root,"Russian")
for _,entry in ipairs(Keys.defaults) do check(type(ru["BG3AccessWorldBinding"..entry.id])=="string","Russian binding label: "..entry.label) end
-- Browsing keeps its order while things move (2026-11-30): the second object moving behind the
-- third between presses is still heard second, and the third after it, none skipped or repeated.
do
    local tour=fixture()
    for i=#tour.items,1,-1 do table.remove(tour.items,i) end
    local a={id="a",entity="a",name="Alpha",kind="items",position={1,0,0},visible=true}
    local b={id="b",entity="b",name="Beta",kind="items",position={2,0,0},visible=true}
    local c={id="c",entity="c",name="Gamma",kind="items",position={3,0,0},visible=true}
    tour.items[1],tour.items[2],tour.items[3]=a,b,c
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Alpha",1,true),"the tour starts nearest first")
    b.position={5,0,0}
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Beta",1,true),"an object that moved farther is still next: "..tostring(tour.spoken[#tour.spoken]))
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Gamma",1,true),"and the one after it is not skipped")
    -- The selected object leaves the list: the next press goes on from where it stood.
    table.remove(tour.items,3)
    tour.tick(1); tour.key("PAGEDOWN")
    check((tour.spoken[#tour.spoken] or ""):find("Alpha",1,true),"after the last one gone, the tour wraps to the first")
end
-- Goal 4 (2026-11-30): a quest whose target is on another level says where and how to go.
do
    local far=fixture()
    local toward={id="toward/f1",name="passage toward the target",kind="quests",questMarker=true,marker=true,near=3,
        otherLevel=true,position={8,0,0},visible=true}
    far.items[#far.items+1]={id="questrow/far",questRow=true,questId="FAR",name="Far Quest",objective="Go there",
        rank=1,kind="quests",marker=true,visible=true,position={8,0,0},targets={toward}}
    local resolve=far.host.resolve
    far.host.resolve=function(id) if id==toward.id then return toward end return resolve(id) end
    far.tick(1); far.key("PAGEDOWN",2)
    local said=far.spoken[#far.spoken] or ""
    check(said:find("Far Quest, Go there. target in another area, passage toward the target",1,true)
        and said:find("metres",1,true),"a way toward a target on another level is said with its direction and distance: "..said)
    local travel={id="travel/L",name="fast travel: Shrine",kind="quests",questMarker=true,marker=true,near=3,
        otherLevel=true,travel=true,area="The Lands",position={0,0,0},visible=true}
    far.items[#far.items].targets={travel}
    far.tick(1); far.key("PAGEUP",2); far.key("PAGEDOWN",2)
    said=far.spoken[#far.spoken] or ""
    check(said:find("target in The Lands, fast travel: Shrine",1,true) and not said:find("metres",1,true),
        "a shrine to travel to names the visited area and says no route: "..said)
    far.key("I")
    check((far.spoken[#far.spoken] or ""):find("Ctrl+M",1,true) and #far.acted==0,"I on a shrine says how to travel instead of walking")
end
-- Goal 5 (2026-11-30): what a quest row says when there is no target.
do
    local none=fixture()
    local explore={id="explore/f2",name="unexplored place",kind="quests",questMarker=true,marker=true,near=3,
        explore=true,position={0,0,6},visible=true}
    local row={id="questrow/none",questRow=true,questId="NONE",name="Lost Quest",objective="Find it",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,6},targets={explore},noTarget="map"}
    none.items[#none.items+1]=row
    local resolve=none.host.resolve
    none.host.resolve=function(id) if id==explore.id then return explore end return resolve(id) end
    none.tick(1); none.key("PAGEDOWN",2)
    local said=none.spoken[#none.spoken] or ""
    check(said:find("Lost Quest, Find it. No target on the map, unexplored place",1,true) and said:find("metres",1,true),
        "no target: the row says so and offers the nearest unexplored place with its distance: "..said)
    row.targets={}; row.noTarget="combat"; row.position={0,0,0}
    none.tick(1); none.key("PAGEUP",2); none.key("PAGEDOWN",2)
    check((none.spoken[#none.spoken] or ""):find("Lost Quest, Find it. Fight; when it is quiet, a target will appear",1,true),
        "in a fight the row says to fight first: "..tostring(none.spoken[#none.spoken]))
    none.key("I")
    check((none.spoken[#none.spoken] or ""):find("Fight; when it is quiet",1,true),"I on it says the same instead of walking")
    row.noTarget="explored"
    none.tick(1); none.key("PAGEUP",2); none.key("PAGEDOWN",2)
    check((none.spoken[#none.spoken] or ""):find("this level is explored: look in the journal",1,true),
        "a fully explored level says to look in the journal")
    -- The player's setting (2026-12-04): Quest targets lists only quests with a target to walk to.
    local marker={id="quest/m1",name="Helm",kind="quests",questMarker=true,marker=true,near=3,position={0,0,4},visible=true}
    none.items[#none.items+1]={id="questrow/marked",questRow=true,questId="MARKED",name="Marked Quest",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,4},targets={marker}}
    none.items[#none.items+1]={id="questrow/bare",questRow=true,questId="BARE",name="Bare Quest",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,0},targets={}}
    none.items[#none.items+1]={id="questrow/story",questRow=true,storyRow=true,name="Other story items",
        kind="quests",marker=true,visible=true,position={0,0,2},targets={marker}}
    row.noTarget="map"; row.targets={explore}
    none.tick(1)
    local before=none.nav.status().items
    none.nav.config.hideTargetless=true; none.tick(1)
    check(none.nav.status().items==before-2,"hidden: the quest offered only an unexplored place and the quest with no target")
    none.key("PAGEUP",2); none.key("PAGEDOWN",2)
    local first=none.spoken[#none.spoken] or ""
    check(first:find("Marked Quest",1,true) and not first:find("Lost Quest",1,true),"the quest with a marker stays: "..first)
    none.nav.config.hideTargetless=false; none.tick(1)
    check(none.nav.status().items==before,"turning the setting off lists them again")
end
-- No route to a far target (live 2026-11-30: a quest lead 160 m off, ErrorCause 1): walk part of
-- the way toward it instead of saying "no path".
do
    local hop=fixture()
    local far={id="trigger/far",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,100},visible=true}
    hop.items[#hop.items+1]={id="questrow/hop",questRow=true,questId="HOP",name="Hop Quest",objective="Reach it",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=hop.host.resolve
    hop.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    hop.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>35 then return {reached=false} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]}}
    end
    hop.tick(1); hop.key("PAGEDOWN",2); hop.key("I")
    local said=hop.spoken[#hop.spoken] or ""
    local walked=hop.acted[#hop.acted]
    check(walked and walked.move and walked.position[3]>25 and walked.position[3]<35 and said:find("Moving toward it",1,true)
        and said:find("70",1,true), "with no route to a far target the party walks the farthest routable stretch toward it: "..said)
    -- At the hop's end the walk goes on by itself (live 2026-12-12: one hop, then silence).
    local hops=1
    for _=1,6 do
        local last=hop.acted[#hop.acted]
        hop.actor({context="A/player",position={last.position[1],last.position[2],last.position[3]},entity="player",name="Player",combat=false})
        hop.tick(0.1)
        if hop.acted[#hop.acted]~=last then hops=hops+1 end
        if hop.acted[#hop.acted].position[3]>=97 then break end
    end
    local final=hop.acted[#hop.acted]
    check(hops>=3 and final.position[3]>=97,"hop after hop until a route reaches the target: "..hops.." orders, last at "..final.position[3])
    -- The same for a walk to the cursor (Backspace): it goes on toward the cursor's point, not
    -- toward the end of its first hop (live 2026-12-14: it "arrived" there, 88 m short).
    local cur=fixture()
    cur.host.path=hop.host.path
    cur.tick(1); cur.nav.cursor={0,0,100}; cur.key("BACKSPACE")
    local cursorHops=1
    for _=1,6 do
        local last=cur.acted[#cur.acted]
        cur.actor({context="A/player",position={last.position[1],last.position[2],last.position[3]},entity="player",name="Player",combat=false})
        cur.tick(0.1)
        if cur.acted[#cur.acted]~=last then cursorHops=cursorHops+1 end
        if cur.acted[#cur.acted].position[3]>=97 then break end
    end
    check(cursorHops>=3 and cur.acted[#cur.acted].position[3]>=97,
        "a walk to the cursor goes hop after hop to the cursor: "..cursorHops.." orders, last at "..cur.acted[#cur.acted].position[3])
    -- When the straight line toward it has no route (a ravine across it), a hop fanned out to
    -- one side that ends nearer is walked (live 2026-12-14, north of the windmill).
    local fan=fixture()
    fan.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>45 or to[1]>-5 then return {reached=false} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]}}
    end
    fan.tick(1); fan.nav.cursor={0,0,100}; fan.key("BACKSPACE")
    local side=fan.acted[#fan.acted]
    check(side and side.move and side.position[1]<-5 and side.position[3]>30 and (fan.spoken[#fan.spoken] or ""):find("Moving toward it",1,true),
        "with the straight line blocked a hop off to one side is walked: "..(fan.spoken[#fan.spoken] or ""))
    -- A hop that stands still on the way goes on from where the character stands.
    local stall=fixture()
    stall.host.path=hop.host.path
    stall.tick(1); stall.nav.cursor={0,0,100}; stall.key("BACKSPACE")
    local orders=#stall.acted
    stall.actor({context="A/player",position={0,0,15},entity="player",name="Player",combat=false})
    for _=1,25 do stall.tick(0.2) end
    local again=stall.acted[#stall.acted]
    check(#stall.acted>orders and again.move and again.position[3]>40,"a hop that stood still goes on from there: "..table.concat(stall.spoken," | "))
    -- A hop that gets no closer ends the walk and says so, instead of circling.
    local stuck=fixture()
    stuck.items[#stuck.items+1]=hop.items[#hop.items]
    stuck.host.resolve=hop.host.resolve
    local first=true
    stuck.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        if d>35 then return {reached=false} end
        -- Every hop from the first's end leads sideways, no nearer.
        if not first then return {reached=true,cost=d,destination={from[1]+30,from[2],from[3]}} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]}}
    end
    stuck.tick(1); stuck.key("PAGEDOWN",2); stuck.key("I")
    first=false
    local at=stuck.acted[#stuck.acted]; local orders=#stuck.acted
    stuck.actor({context="A/player",position={at.position[1],at.position[2],at.position[3]},entity="player",name="Player",combat=false})
    stuck.tick(0.1)
    check(#stuck.acted==orders and (stuck.spoken[#stuck.spoken] or ""):find("No route toward the target",1,true),
        "a hop that gets no closer ends the walk: "..(stuck.spoken[#stuck.spoken] or ""))
end
-- A cursor key stops a walk the mod started (the player's wish, 2026-12-12), once per press;
-- with no walk it only moves the cursor.
do
    local g=fixture()
    g.host.path=function() return {reached=true,cost=30,destination={0,0,30}} end
    g.tick(1); g.key("PAGEDOWN"); g.key("HOME"); g.key("BACKSPACE")
    local before=#g.acted
    g.hold("W"); g.unhold()
    check(#g.acted==before+1 and g.acted[#g.acted].position[3]==0 and (g.spoken[#g.spoken] or ""):find("Stopped",1,true),
        "W stops the walk with an order at the character's feet: "..(g.spoken[#g.spoken] or ""))
    g.actor({context="A/player",position={0,0,30},entity="player",name="Player",combat=false}); g.tick(0.1)
    local spoken=#g.spoken
    g.hold("UP"); g.unhold()
    local stopped=false
    for i=spoken+1,#g.spoken do if g.spoken[i]:find("Stopped",1,true) then stopped=true end end
    check(#g.acted==before+1 and not stopped,"with no walk an arrow key only moves the cursor")
end
-- No way but through a door the character cannot open (GO Mods' idea): the route is said
-- through it, and I walks up to the door instead of part of the way.
do
    local g=fixture()
    local far={id="trigger/gated",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,100},visible=true}
    g.items[#g.items+1]={id="questrow/gated",questRow=true,questId="GATE",name="Gate Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local door={id="gate",entity="gate entity",position={0,0,20},along=20}
    g.host.doorOnWay=function() return door end
    g.host.path=function(from,to,entity,target)
        if target=="gate entity" then return {reached=true,cost=19,nodes={{0,0,10},{0,0,19}},destination={0,0,19}} end
        return {reached=false}
    end
    g.tick(1); g.key("PAGEDOWN",2)
    local said=table.concat(g.spoken," | ")
    check(said:find("route through a shut door, 20",1,true),"a target behind a shut door says the door and how far: "..said)
    door.name="Iron gate"; door.locked=true; g.key("PAGEDOWN")
    check((g.spoken[#g.spoken] or ""):find("route through a locked door, Iron gate, 20",1,true),
        "a door in sight is named and said locked")
    g.key("I")
    local walked=g.acted[#g.acted]; said=g.spoken[#g.spoken] or ""
    check(walked and walked.move and walked.position[3]==19 and said:find("Moving to the shut door on the way",1,true),
        "I walks up to the door in the way: "..said)
    g.actor({context="A/player",position={0,0,19},entity="player",name="Player",combat=false}); g.tick(0.1)
    check((g.spoken[#g.spoken] or ""):find("At the shut door",1,true),"arriving at the door says so and how to open it")
end
-- A walk whose character goes far more than its route without getting there (live 2026-12-14:
-- a 24 m route to an edge walked round the village for 90 s) is walked again in short legs to
-- the points of the mod's own route from where it stands.
do
    local g=fixture()
    g.host.path=function(from,to)
        local d=math.sqrt((to[1]-from[1])^2+(to[3]-from[3])^2)
        local nodes={}
        for i=1,8 do local f=i/8; nodes[i]={from[1]+(to[1]-from[1])*f,0,from[3]+(to[3]-from[3])*f} end
        return {reached=true,cost=d,destination={to[1],to[2],to[3]},nodes=nodes}
    end
    g.tick(1); g.nav.cursor={0,0,40}; g.key("BACKSPACE")
    local orders=#g.acted
    check(g.acted[orders].position[3]==40,"the walk orders the route's end")
    for x=5,110,5 do
        g.actor({context="A/player",position={x,0,0},entity="player",name="Player",combat=false}); g.tick(0.5)
    end
    local leg=g.acted[#g.acted]
    check(#g.acted>orders and leg.move and leg.position[3]<40,"far off its route the walk goes on in a short leg of its own route: "..
        tostring(#g.acted-orders).." new orders, last at z "..tostring(leg.position[3]))
end
-- No way but a jump across a gap (GO Mods' idea): I walks to the edge, and there the landing
-- goes under the cursor; the jump itself is the player's.
do
    local g=fixture()
    local far={id="trigger/across",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/across",questRow=true,questId="JUMP",name="Jump Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.path=function() return {reached=false} end
    local asked
    g.host.jumpToward=function(from,goal,entity,near) asked={goal=goal,near=near}
        return {takeoff={0,0,12},landing={0,0.5,17},gap=5,walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    local walked=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(asked and asked.goal[3]==40 and walked and walked.move and walked.position[3]==12 and said:find("needs a jump of 5",1,true),
        "with no route but a jump, I walks to the edge and says the jump: "..said)
    g.actor({context="A/player",position={0,0,12},entity="player",name="Player",combat=false}); g.tick(0.1)
    said=table.concat(g.spoken," | ")
    local cursor=g.nav.status().cursor
    check(said:find("At the edge; the landing is under the cursor",1,true) and cursor and math.abs(cursor[3]-17)<0.01,
        "at the edge the landing is under the cursor: "..said)
end
-- With "Jump across gaps on the way" on (the default) and the combat layer able to use an action
-- at a point, the walk jumps itself at the edge with the game's Jump, and once landed walks on to
-- the same target. The game's refusal there is said with the player's own way; off, the jump
-- stays the player's.
for _,case in ipairs({"jump","refused","off"}) do
    local used
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(spell,point,done) used={spell=spell,point=point,done=done}; return true end})
    g.nav.config.autoJump=case~="off"
    local far={id="trigger/leap",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/leap",questRow=true,questId="LEAP",name="Leap Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local across=false
    g.host.path=function(from) if across then return {reached=true,cost=22,destination={0,0,39},nodes={{0,0,30},{0,0,39}}} end return {reached=false} end
    g.host.jumpToward=function() return {takeoff={0,0,12},landing={0,0.5,17},gap=5,walk={reached=true,cost=12,nodes={{0,0,6},{0,0,12}},destination={0,0,12}}} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    g.actor({context="A/player",position={0,0,12},entity="player",name="Player",combat=false}); g.tick(0.1)
    local said=g.spoken[#g.spoken] or ""
    if case=="off" then
        check(used==nil and said:find("At the edge; the landing is under the cursor",1,true),"with the setting off the jump is the player's: "..said)
    elseif case=="refused" then
        check(used and used.spell=="Projectile_Jump" and said:find("Jumping across, 5",1,true),"at the edge the walk jumps itself: "..said)
        used.done(false,"Target is too far!")
        said=g.spoken[#g.spoken] or ""
        check(said:find("The jump is not made: Target is too far. At the edge; the landing is under the cursor",1,true),
            "a jump the game will not make is said with the player's own way: "..said)
    else
        check(used and used.spell=="Projectile_Jump" and math.abs(used.point[3]-17)<0.01 and said:find("Jumping across, 5",1,true),
            "at the edge the walk jumps itself, at the landing: "..said)
        used.done(true)
        local orders=#g.acted
        across=true
        g.actor({context="A/player",position={0,0.5,16.5},entity="player",name="Player",combat=false})
        for _=1,10 do g.tick(0.3) end
        local walked=g.acted[#g.acted]
        check(#g.acted>orders and walked.move and walked.position[3]==39,"once landed the walk goes on to the target: "..table.concat(g.spoken," | "))
    end
end
-- A jump that never lands is said, and the landing stays under the cursor.
do
    local used
    local g=fixture({action=function() return false end,review=function() end,
        useAtPoint=function(spell,point,done) used={done=done}; return true end})
    local far={id="trigger/stay",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={0,0,40},visible=true}
    g.items[#g.items+1]={id="questrow/stay",questRow=true,questId="STAY",name="Stay Quest",objective="Cross",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,40},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.path=function() return {reached=false} end
    g.host.jumpToward=function() return {takeoff={0,0,0},landing={0,0.5,5},gap=5,walk={reached=true,cost=0,destination={0,0,0}}} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    used.done(true)
    for _=1,50 do g.tick(0.3) end
    check((g.spoken[#g.spoken] or ""):find("The jump was not made",1,true),"a jump that never lands is said: "..(g.spoken[#g.spoken] or ""))
end
-- A target on another island of the level, behind a passage the game does not route through
-- (live 2026-12-13: nine of eleven near Tav): the walk goes to the passage, uses it ("Go through
-- passages on the way", on by default), and walks on to the target from the far side. Off, it
-- stops at the passage and says how to go through.
for _,use in ipairs({true,false}) do
    local g=fixture()
    g.nav.config.usePassages=use
    local far={id="trigger/below",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/below",questRow=true,questId="DOWN",name="Down Quest",objective="Go down",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return hatch end return resolve(id) end
    local asked
    g.host.passageOnWay=function(from,goal) asked=goal; if from[1]<100 then return {id="hatch",name="wooden hatch",position={0,0,10}} end end
    g.host.passageName=function() return "wooden hatch" end
    g.host.path=function(from,to,entity,target)
        if target=="hatch entity" then return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}} end
        if from[1]>=100 then return {reached=true,cost=20,nodes={{500,0,510},{500,0,518}},destination={500,0,518}} end
        return {reached=false}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    local walked=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(asked and asked[3]==520 and walked and walked.move and walked.position[3]==9
        and said:find("Moving to wooden hatch on the way, 9",1,true),
        "with no route but through a passage, the walk goes to the passage: "..said)
    local orders=#g.acted
    g.actor({context="A/player",position={0,0,9},entity="player",name="Player",combat=false}); g.tick(0.1)
    said=g.spoken[#g.spoken] or ""
    if use then
        local used=g.acted[#g.acted]
        check(#g.acted==orders+1 and used.target=="hatch entity" and not used.move and said:find("Going through wooden hatch",1,true),
            "at the passage the walk uses it: "..said)
        g.actor({context="A/player",position={500,0,500},entity="player",name="Player",combat=false})
        g.tick(0.1); g.tick(2); g.tick(0.1)
        local on=g.acted[#g.acted]; said=g.spoken[#g.spoken] or ""
        check(on and on.move and on.position[3]==518 and said:find("Moving",1,true),
            "out on the far side the walk goes on to the target: "..said)
    else
        check(#g.acted==orders and said:find("At wooden hatch on the way; V lists it, I goes through",1,true),
            "with the setting off the walk stops at the passage and says how to go through: "..said)
    end
end
-- A passage the game keeps from plain use (live 2026-12-13, the stony crevice: InteractionDisabled,
-- I did nothing) is said and not walked to; a walk to a passage that stops a few metres short
-- (the game's approach to the item) uses it from there.
do
    local g=fixture()
    local far={id="trigger/crevice",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/crevice",questRow=true,questId="CREVICE",name="Crevice Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.passageOnWay=function() return {id="crevice",name="stony crevice",position={0,0,10},disabled=true,fits="small"} end
    g.host.path=function() return {reached=false} end
    g.tick(1); g.key("PAGEDOWN",2)
    local orders=#g.acted
    g.key("I")
    local said=g.spoken[#g.spoken] or ""
    check(#g.acted==orders and said:find("the way on is through stony crevice, which cannot be used plainly, only a small character fits through",1,true),
        "a passage the game disables is said and not walked to: "..said)
end
do
    local g=fixture()
    local far={id="trigger/short",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/short",questRow=true,questId="SHORT",name="Short Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,10},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return hatch end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",position={0,0,10}} end
    g.host.path=function(_,_,_,target)
        if target=="hatch entity" then return {reached=true,cost=9,nodes={{0,0,5},{0,0,9}},destination={0,0,9}} end
        return {reached=false}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    g.actor({context="A/player",position={0,0,6},entity="player",name="Player",combat=false})
    for _=1,6 do g.tick(1) end
    local used=g.acted[#g.acted]
    check(used and used.target=="hatch entity" and (table.concat(g.spoken," | ")):find("Going through the passage",1,true),
        "a walk that stops 4 m short of the passage uses it from there")
end
-- A locked passage (live 2026-12-13, the old wooden doors): said at once, not tried; one found
-- locked only on trying it is said so when nothing came of it.
for _,known in ipairs({true,false}) do
    local g=fixture()
    local far={id="trigger/locked",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/locked",questRow=true,questId="LOCKED",name="Locked Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local doors={id="doors",entity="doors entity",name="Old doors",kind="exits",position={0,0,1},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="doors" then return doors end return resolve(id) end
    g.host.passageOnWay=function() return {id="doors",name="old doors",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    local locked=known
    g.host.passageLocked=function() return locked end
    g.tick(1); g.key("PAGEDOWN",2)
    local orders=#g.acted
    g.key("I")
    if known then
        check(#g.acted==orders and (g.spoken[#g.spoken] or ""):find("At old doors on the way; it is locked",1,true),
            "a locked passage is said and not tried: "..(g.spoken[#g.spoken] or ""))
    else
        locked=true
        for _=1,20 do g.tick(1) end
        check((g.spoken[#g.spoken] or ""):find("it is locked: a key or picking the lock opens it",1,true),
            "a passage found locked on trying says so: "..(g.spoken[#g.spoken] or ""))
    end
end
-- A passage not yet in the scan when the walk gets there is asked again a moment later.
do
    local g=fixture()
    local far={id="trigger/late",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/late",questRow=true,questId="LATE",name="Late Quest",objective="Go in",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,1},visible=true}
    local known=false
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return known and hatch or nil end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    known=true; g.tick(1); g.tick(1)
    local used=g.acted[#g.acted]
    check(used and used.target=="hatch entity" and (g.spoken[#g.spoken] or ""):find("Going through the passage",1,true),
        "a passage resolved a moment late is still used: "..(g.spoken[#g.spoken] or ""))
end
-- A passage that does not take the party: said after a while, and the walk ends.
do
    local g=fixture()
    local far={id="trigger/stuck",name="someone",kind="quests",questMarker=true,marker=true,near=3,act="talk",
        position={500,0,520},visible=true}
    g.items[#g.items+1]={id="questrow/stuck",questRow=true,questId="STUCK",name="Stuck Quest",objective="Go down",
        rank=1,kind="quests",marker=true,visible=true,position={500,0,520},targets={far}}
    local hatch={id="hatch",entity="hatch entity",name="Wooden hatch",kind="exits",position={0,0,1},visible=true}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far elseif id=="hatch" then return hatch end return resolve(id) end
    g.host.passageOnWay=function() return {id="hatch",position={0,0,1}} end
    g.host.path=function() return {reached=false} end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    check((g.spoken[#g.spoken] or ""):find("Going through the passage",1,true),"a passage within reach is used at once: "..(g.spoken[#g.spoken] or ""))
    for _=1,20 do g.tick(1) end
    check((g.spoken[#g.spoken] or ""):find("The passage did not take the party",1,true),
        "a passage that moves nobody is said: "..(g.spoken[#g.spoken] or ""))
end
-- Delete, the quest guide (2026-11-30): toward a target out of sight, to the nearest ground the
-- game routes to; I keeps its standard meaning and refuses a target it cannot see.
do
    local g=fixture()
    local far={id="laezel",entity="laezel",name="someone",kind="quests",act="talk",near=3,position={0,26,150},visible=false}
    g.items[#g.items+1]={id="questrow/guide",questRow=true,questId="G",name="Guide Quest",objective="Find her",
        rank=1,kind="quests",marker=true,visible=true,position={0,26,150},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local asked
    g.host.reach=function(_,to,_,target,near)
        asked={to=to,target=target,near=near}
        return {reached=true,approach=true,cost=160,destination={0,22,148}}
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("I")
    check(#g.acted==0 and (g.spoken[#g.spoken] or ""):find("Target no longer available",1,true),"I still acts only on a target in sight")
    g.key("DELETE")
    local walked=g.acted[#g.acted]; local said=g.spoken[#g.spoken] or ""
    check(walked and walked.move and not walked.target and walked.position[3]==148 and asked and asked.target==nil and asked.near==3
        and said:find("nearest reachable spot",1,true),"Delete walks toward an unseen target to the nearest ground: "..said)
    g.host.reach=function() return {reached=false} end
    g.host.path=function() return {reached=false} end
    g.key("DELETE")
    check((g.spoken[#g.spoken] or ""):find("No route toward the target",1,true),"with no route at all the guide says so")
end
-- The game refuses a move order 236 m into unexplored ground (live 2026-11-30): the guide orders
-- the farthest point of the game's route it accepts, goes on from each leg's end, and Shift+Delete
-- stops it with an order at the character's feet.
do
    local g=fixture()
    local journal={}
    g.host.playtest=function(kind,detail) journal[#journal+1]={kind=kind,detail=detail} end
    local far={id="far",entity="far",name="someone",kind="quests",act="talk",near=3,position={0,0,100},visible=false}
    g.items[#g.items+1]={id="questrow/legs",questRow=true,questId="L",name="Leg Quest",objective="Go",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    local here={0,0,0}
    g.host.reach=function(from,to)
        local nodes={}
        for z=math.floor(from[3])+5,99,5 do nodes[#nodes+1]={0,0,z} end
        nodes[#nodes+1]={0,0,99}
        return {reached=true,cost=99-from[3],nodes=nodes,destination={0,0,99}}
    end
    local orders={}
    g.host.act=function(_,p,target,move)
        orders[#orders+1]=p
        if math.abs(p[3]-here[3])>60 then return false end
        g.acted[#g.acted+1]={position=p,target=target,move=move}; return true
    end
    g.tick(1); g.key("PAGEDOWN",2); g.key("DELETE")
    local first=g.acted[#g.acted]
    check(first and first.position[3]==50 and #orders==3,"a refused far order falls back to the farthest accepted point of the route: "
        ..tostring(first and first.position[3]))
    here={0,0,50}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    local second=g.acted[#g.acted]
    check(second and second.position[3]==99,"arriving at a leg's end orders the next leg")
    here={0,0,99}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    check((g.spoken[#g.spoken] or ""):find("Arrived; the target is near",1,true),"the guide says when it has arrived")
    local ended; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="arrived" and ended.legs==2,"the journal counts the legs")
    here={0,0,0}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    g.key("DELETE"); local before=#g.acted
    g.key("DELETE",1)
    local stopAt=g.acted[#g.acted]
    check(#g.acted==before+1 and stopAt.position[3]==0 and (g.spoken[#g.spoken] or ""):find("Stopped",1,true),
        "Shift+Delete orders a move to the character's own spot")
    here={0,0,50}; g.actor({context="A/player",position=here,entity="player",name="Player",combat=false}); g.tick(0.1)
    check(#g.acted==before+1,"after a stop no further leg is ordered")
end
-- When the controller refuses every point, the server walks a leg of at most 40 m of the route.
do
    local g=fixture()
    local far={id="far2",entity="far2",name="someone",kind="quests",act="talk",near=3,position={0,0,100},visible=false}
    g.items[#g.items+1]={id="questrow/server",questRow=true,questId="S",name="Server Quest",objective="Go",
        rank=1,kind="quests",marker=true,visible=true,position={0,0,100},targets={far}}
    local resolve=g.host.resolve
    g.host.resolve=function(id) if id==far.id then return far end return resolve(id) end
    g.host.reach=function()
        local nodes={}; for z=5,95,5 do nodes[#nodes+1]={0,0,z} end
        return {reached=true,cost=99,nodes=nodes,destination={0,0,99}}
    end
    g.host.act=function() return false end
    local legs={}
    g.host.walkMove=function(_,p) legs[#legs+1]=p; return true end
    local stops=0
    g.host.walkStop=function() stops=stops+1; return true end
    g.tick(1); g.key("PAGEDOWN",2); g.key("DELETE")
    check(#legs==1 and legs[1][3]==40,"the server leg is the farthest route point within 40 m: "..tostring(legs[1] and legs[1][3]))
    g.key("DELETE",1)
    check(stops==1 and (g.spoken[#g.spoken] or ""):find("Stopped",1,true),"Shift+Delete stops a server leg on the server")
end
-- The live test's journal: a walk, and how it ended (2026-11-30).
do
    local trip=fixture()
    local journal={}
    trip.host.playtest=function(kind,detail) journal[#journal+1]={kind=kind,detail=detail} end
    trip.host.path=function() return {reached=true,cost=4,destination={0,0,4}} end
    trip.tick(1); trip.key("PAGEDOWN"); trip.key("HOME"); trip.key("BACKSPACE")
    local started; for _,e in ipairs(journal) do if e.kind=="walk" then started=e.detail end end
    check(started and started.route=="reached" and started.target and started.metres==4,"a walk is journaled with its route")
    trip.actor({context="A/player",position={0,0,3},entity="player",name="Player",combat=false})
    trip.tick(0.1)
    local ended; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="arrived","reaching the target ends the walk as arrived")
    trip.host.path=function() return {reached=true,cost=6,destination={0,0,9}} end
    trip.key("BACKSPACE")
    for _=1,10 do trip.tick(0.5) end
    ended=nil; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="stopped" and ended.left>=1,"standing still short of it ends the walk as stopped")
end
-- A route that ends in a hazard says that, not what it crosses (WH40KRTAccess's path preview).
do
    local d=fixture()
    d.host.path=function() return {reached=true,cost=9,destination={0,0,9},nodes={{0,0,4},{0,0,9}}} end
    d.host.hazardOnRoute=function() return {name="Acid",at=9,ends=true} end
    d.tick(1); d.key("PAGEDOWN"); d.key("HOME"); d.key("BACKSPACE")
    check((d.spoken[#d.spoken] or ""):find("ends in Acid",1,true),"a route ending in acid says so: "..tostring(d.spoken[#d.spoken]))
end
-- Danger out of a fight (2026-12-01): a walk started in calm stops at harm; one started right
-- after harm (the player getting away) goes on; a found trap is said once with its place; the
-- attacker a log line begins with is placed by the scanner; a route through fire says so.
do
    local d=fixture()
    local journal={}
    d.host.playtest=function(kind,detail) journal[#journal+1]={kind=kind,detail=detail} end
    local stops=0
    d.host.walkStop=function() stops=stops+1; return true end
    d.host.path=function() return {reached=true,cost=9,destination={0,0,9},nodes={{0,0,4},{0,0,9}}} end
    d.host.hazardOnRoute=function() return {name="Fire",at=4} end
    d.tick(1); d.key("PAGEDOWN"); d.key("HOME"); d.key("BACKSPACE")
    check((d.spoken[#d.spoken] or ""):find("on the way: Fire, in 4.0 metres",1,true),"a route through fire says so: "..tostring(d.spoken[#d.spoken]))
    local acted=#d.acted
    check(d.nav.danger(d.host.time())==true and stops==1 and #d.acted==acted+1,"harm stops a walk started in calm")
    local ended; for _,e in ipairs(journal) do if e.kind=="arrive" then ended=e.detail end end
    check(ended and ended.result=="danger","the stop is journaled as danger")
    d.key("BACKSPACE")
    check(d.nav.danger(d.host.time())==false and stops==1,"a walk started right after harm is not stopped")
    d.items[#d.items+1]={id="statue",entity="statue",name="Statue",kind="neutrals",position={0,0,-6},visible=true}
    d.items[#d.items+1]={id="plate",entity="plate",name="Pressure plate",kind="traps",position={3,0,0},visible=true}
    d.tick(0.5)
    local trapSaid=0
    for _,line in ipairs(d.spoken) do if line:find("^.*Trap: Pressure plate, east, 3.0 metres") then trapSaid=trapSaid+1 end end
    d.tick(0.5); d.tick(0.5)
    local again=0
    for _,line in ipairs(d.spoken) do if line:find("Trap: Pressure plate",1,true) then again=again+1 end end
    check(trapSaid==1 and again==1,"a found trap is said once with its place: "..tostring(d.spoken[#d.spoken]))
    check(d.nav.whereIs("Statue shoots Player for 7")=="Statue, south, 6.0 metres","the attacker is placed: "..tostring(d.nav.whereIs("Statue shoots Player for 7")))
end
-- Parser coverage uses the game's Lua dialect, including injected bootstrap chunks.
for _,name in ipairs({"a11y-world-host","a11y-world-server","a11y-world-ui"}) do check(loadfile(root.."/lua/"..name..".lua")~=nil,"parse "..name) end
-- The pad (controller plan 5a): hold B for navigation, hold Back for information.
do
    local ids={}
    for _,binding in ipairs(Keys.defaults) do ids[binding.id]=true end
    -- The pad's own key lists: both triggers, and B with both triggers.
    ids.padHelp,ids.padHoldHelp=true,true
    for _,layout in ipairs({"dpad","chords"}) do
        local seen,layers,bare={},{},{}
        for _,entry in ipairs(Keys.padFor(layout)) do
            check(entry.tap and Keys.padButtons[entry.tap] or entry.step or ids[entry.id] and (not entry.armed or ids[entry.armed]),
                layout..": pad chord "..tostring(entry.id or entry.tap).." runs an existing keyboard action or a game button")
            check(not seen[entry.chord],layout..": pad chord "..tostring(entry.id or entry.tap).." is unique"); seen[entry.chord]=true
            local modifier=entry.chord//32-1
            if modifier<0 and entry.id=="padHelp" then
                check(entry.chord==Keys.padButtons.TRIGGERS,"both triggers alone name the keys, wherever the world is")
            elseif modifier<0 then check(entry.plain,"a bare button is only taken on the plain HUD"); bare[entry.chord%32]=entry.id
            else
                check(modifier==Keys.padButtons.B or modifier==Keys.padButtons.BACK,"every chord holds B or Back")
                layers[modifier]=(layers[modifier] or 0)+1
            end
        end
        check(layers[Keys.padButtons.BACK]==11,layout..": eleven information chords (markers, the quest guide and how far among them)")
        if layout=="chords" then
            check(next(bare)==nil and layers[Keys.padButtons.B]==24,"chords only: sixteen navigation chords (walk to the cursor on the right trigger) (the threat on the left trigger, the list on both), eight flicks and no bare button")
        else
            local b=Keys.padButtons
            check(bare[b.DPAD_LEFT]=="previous" and bare[b.DPAD_RIGHT]=="next" and bare[b.DPAD_UP]=="categoryPrevious"
                and bare[b.DPAD_DOWN]=="categoryNext" and bare[b.RIGHTSTICK]=="describe","scanner on d-pad: the bare d-pad and R3")
            check(layers[b.B]==24,"scanner on d-pad: sixteen B chords, walk to the cursor, Jump, Sneak, the threat on the left trigger and the list on both among them, and eight flicks")
            check(Keys.padChord("LEFTTRIGGER","B")==22+(1+1)*32,"the left trigger is the extender's virtual button 22")
        end
    end
    -- Scanner on the d-pad, the default.
    local plainHud={context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=true}
    local d,k=fixture(),fixture()
    check(d.nav.config.padLayout=="dpad","the scanner on the d-pad is the default layout")
    d.actor(plainHud); d.tick(); d.tick()
    k.key("PAGEDOWN"); d.button("DPAD_RIGHT")
    check(d.spoken[#d.spoken]==k.spoken[#k.spoken],"bare d-pad right is the next scanner item: "..tostring(d.spoken[#d.spoken]))
    d.button("DPAD_DOWN")
    check((d.spoken[#d.spoken] or ""):find("^Characters, Upper"),"bare d-pad down is the next category")
    d.button("DPAD_RIGHT","B")
    check((d.spoken[#d.spoken] or ""):find("enemies"),"B + d-pad right is the next subcategory: "..tostring(d.spoken[#d.spoken]))
    d.button("RIGHTSTICK"); check(d.spoken[#d.spoken]=="Upper","bare R3 describes the review target")
    -- B + X and Shift+I: the game's own menu for the review target, the same command.
    local menus={}; d.host.contextMenu=function(item) menus[#menus+1]=item.id; return true end
    k.host.contextMenu=d.host.contextMenu
    d.button("X","B"); k.key("I",1)
    check(menus[1]=="upper" and menus[2]==k.nav.selected,"B + X and Shift+I open the game's menu for the review target")
    d.host.contextMenu=function() return false end
    d.button("X","B"); check(d.spoken[#d.spoken]=="Game menu unavailable","a refused menu says so")
    local spoken=#d.spoken
    d.button("DPAD_UP","B"); d.button("DPAD_DOWN","B")
    check(d.pad.taps[1]==Keys.padButtons.DPAD_UP and d.pad.taps[2]==Keys.padButtons.DPAD_DOWN and #d.spoken==spoken,
        "B + d-pad up and down hand Jump and Sneak to the game, silently")
    local function published(f,button,modifier)
        for _,chord in ipairs(f.pad.chords) do if chord==Keys.padChord(button,modifier) then return true end end
    end
    check(published(d,"DPAD_LEFT") and published(d,"RIGHTSTICK"),"the plain HUD publishes the bare buttons")
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=false}); d.tick()
    check(not published(d,"DPAD_LEFT") and not published(d,"DPAD_UP") and not published(d,"RIGHTSTICK") and published(d,"DPAD_UP","B"),
        "readied action or unknown HUD: the bare d-pad and R3 are the game's, the chords stay")
    -- With an action readied, bare up and down stay the scanner's, so the game's own (Jump, and
    -- Examine on a held down) stays under B (2026-12-04: Examine opened unasked); left and right
    -- are the game's target cycle. On the radial all are the game's.
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=false,armed="Mage Armour"}); d.tick()
    check(published(d,"DPAD_UP") and published(d,"DPAD_DOWN") and not published(d,"DPAD_LEFT") and not published(d,"RIGHTSTICK")
        and published(d,"DPAD_UP","B"),"aiming: bare up and down are the scanner's, left and right the game's")
    d.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,plain=false,armed="Mage Armour",radials=true}); d.tick()
    check(not published(d,"DPAD_UP") and not published(d,"DPAD_DOWN"),"on the radial the bare d-pad is the game's")
    check(published(d,"TRIGGERS") and published(d,"TRIGGERS","B"),"both triggers name the keys even on the radial")
    -- Walk to the cursor on B + the right trigger always; the quest guide on Back + the right
    -- trigger only while the quest helper is the guide, else that chord is left free.
    d.actor(plainHud); d.tick()
    check(published(d,"RIGHTTRIGGER","B"),"B + right trigger walks to the cursor")
    check(d.nav.config.questHelp~="lead" and not published(d,"RIGHTTRIGGER","BACK"),"with the guide off its chord is free")
    d.nav.config.questHelp="lead"; d.tick()
    check(published(d,"RIGHTTRIGGER","BACK"),"with the guide on, Back + right trigger is the guide")
    d.nav.config.questHelp="hints"; d.tick()
    -- The key lists: Ctrl+F1 on the keyboard, both triggers on the pad, B and both triggers for every chord.
    do
        local h=fixture()
        h.actor(plainHud); h.tick()
        h.key("F1",2)
        local said=h.spoken[#h.spoken] or ""
        check(said:find("^W, A, S, D, move the cursor%. Interact at cursor, RETURN%. Move to cursor, BACKSPACE")
            and said:find("Game menu for review target, Shift%+I") and not said:find("Turn order"),"Ctrl+F1 names the world's keys: "..said)
        local planned=0; h.host.path=function() planned=planned+1; return {reached=true,cost=2,straight=true} end
        h.button("TRIGGERS")
        said=h.spoken[#h.spoken] or ""
        check(said:find("^Left stick, walk%. A, the game's interact") and said:find("Next scanner item, D%-pad Right")
            and said:find("Interact with review target, B %+ A") and said:find("Describe review target, B %+ Y, Right stick press")
            and said:find("Hold B for navigation, hold View button for information"),"both triggers name the pad's: "..said)
        h.button("TRIGGERS","B")
        said=h.spoken[#h.spoken] or ""
        check(said:find("Interact with review target, B %+ A") and said:find("B %+ left stick, step the cursor one cell")
            and said:find("Jump, B %+ D%-pad Up") and said:find("Where am I, View button %+ A")
            and not said:find("Who can reach") and not said:find("Turn order") and not said:find("both triggers"),
            "B and both triggers name every chord, the fight's left out in calm: "..said)
        h.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,plain=true}); h.tick()
        h.button("TRIGGERS","B")
        said=h.spoken[#h.spoken] or ""
        check(said:find("Who can reach the spot, B %+ Left trigger") and said:find("Character status, View button %+ Y, while aiming Aiming details"),
            "in a fight the B list has the fight's chords: "..said)
        h.button("TRIGGERS")
        said=h.spoken[#h.spoken] or ""
        check(said:find("^Left stick, the game's cursor") and said:find("Turn order, View button %+ X"),"in a fight the pad list adds the fight's: "..said)
        h.key("F1",2)
        said=h.spoken[#h.spoken] or ""
        check(said:find("Open the action bar, TAB") and said:find("Who can reach the spot, Shift%+SEMICOLON"),"in a fight Ctrl+F1 adds the fight's keys: "..said)
        check(planned==0,"asking for the keys plans no move")
    end
    -- Chords only.
    local keyed,padded=fixture(),fixture()
    padded.nav.config.padLayout="chords"; padded.tick()
    keyed.key("PAGEDOWN"); padded.button("DPAD_DOWN","B")
    check(padded.spoken[#padded.spoken]==keyed.spoken[#keyed.spoken],"B + d-pad down is Page Down: "..tostring(padded.spoken[#padded.spoken]))
    check(#padded.pad.chords==#Keys.padFor("chords")-1 and padded.pad.context:find("^pad/world/"),"the world publishes its pad chords beside its keys, the quest guide's only with the guide on")
    padded.button("DPAD_RIGHT","B")
    check((padded.spoken[#padded.spoken] or ""):find("^Characters, Upper"),"B + d-pad right is the next category")
    local count=#padded.spoken
    padded.pad.queue[1]={"pad/world/old/0",Keys.padChord("DPAD_DOWN","B")}; padded.tick()
    check(#padded.spoken==count,"a chord from an old context does nothing")
    check(padded.pad.enabled==true,"pad chords are on by default")
    padded.nav.config.padChords=false; padded.tick()
    check(padded.pad.enabled==false,"the setting switches pad chords off in the extender")
    -- On the pad: no keyboard context, and the cursor is the character.
    local onPad=fixture()
    onPad.actor({context="A/player",position={3,0,0},entity="player",name="Player",combat=false,keyboard=false})
    onPad.host.release(); onPad.tick()
    check(onPad.context()==nil and onPad.pad.context~=nil,"on the pad only the pad context is published")
    check(onPad.nav.status().keyboard==false and onPad.nav.status().cursor[1]==3,"on the pad the cursor follows the character")
    onPad.button("START","B"); onPad.tick()
    check(onPad.nav.status().settings and #onPad.pad.chords==6,"B + Start opens navigation settings, read with bare pad buttons")
    local before=onPad.spoken[#onPad.spoken]
    onPad.button("DPAD_DOWN")
    check(onPad.spoken[#onPad.spoken]~=before,"d-pad down moves through the settings")
    onPad.button("B")
    check(not onPad.nav.status().settings and onPad.spoken[#onPad.spoken]=="Mod settings closed","B closes them")
    -- The saved off switch reaches the extender when the layer starts, before any character.
    local switched
    Core.new(setmetatable({loadConfig=function() return {padChords=false} end,padEnabled=function(on) switched=on end},
        {__index=onPad.host}),Keys,Audio)
    check(switched==false,"pad chords switched off in the settings are off from the start")
    -- The game's pan mode: the cursor is the camera's look-at point, the listener faces its way.
    local pan=fixture()
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={6,0,0},yaw=90})
    pan.tick()
    check(pan.nav.status().cursor[1]==6 and pan.nav.status().facing==90,"in pan mode the cursor is the camera's aim and the listener its yaw")
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,aim={6,0,0},yaw=180})
    pan.tick()
    check(pan.nav.status().cursor[1]==0 and pan.nav.status().facing==180,"in a fight the view swings on its own: the cursor stays the character")
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,2},stick=true})
    pan.tick()
    pan.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,2}})
    pan.tick(0.5)
    local said=pan.spoken[#pan.spoken] or ""
    check(said:find("Door",1,true),"panning onto an object names it when the view settles: "..said)
    -- In a fight, on our turn, the cursor follows the game's selector, and the path is said
    -- once, when the stick rests, as when the keyboard's cursor settles.
    local sel=fixture()
    sel.route({reached=true,cost=4,straight=true})
    local function fighter(selector,stick)
        sel.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector=selector,stick=stick,movement=9,yaw=0})
    end
    fighter({0,0,1}); sel.tick()
    local before=#sel.spoken
    for z=2,4 do fighter({0,0,z},true); sel.tick(0.2) end
    fighter({0,0,4})
    local paths=0
    for i=before+1,#sel.spoken do if sel.spoken[i]:find("Path length",1,true) then paths=paths+1 end end
    check(sel.nav.status().cursor[3]==4 and paths==0,"in a fight the cursor follows the selector, quiet while it moves")
    sel.tick(0.2); sel.tick(0.3)
    said=sel.spoken[#sel.spoken] or ""
    check(said=="Path length, 4.0 metres, Remaining movement, 9.0 metres","the path is said when the selector rests: "..said)
    sel.tick(0.5); check(sel.spoken[#sel.spoken]==said and #sel.spoken==before+1,"and only once")
    -- A resting place in fire is said with the path, where it can still change the choice.
    sel.host.hazardOnRoute=function() return {name="Fire",at=4,ends=true} end
    fighter({0,0,6},true); sel.tick(0.2); fighter({0,0,6}); sel.tick(0.2); sel.tick(0.3)
    said=sel.spoken[#sel.spoken] or ""
    check(said=="Path length, 4.0 metres, Remaining movement, 9.0 metres, ends in Fire","a resting place in fire says so: "..said)
    sel.host.hazardOnRoute=nil
    -- With an action readied that is used at the ground (Jump), a resting place is where it
    -- goes: no walking route, and the combat module answers for the point.
    local rested={}
    local jumping=fixture({aimsAtGround=function() return true end,restAt=function(p) rested[#rested+1]=p end,
        review=function() end,planSpot=function() error("no planned spot while jumping") end,clearSpot=function() end})
    jumping.route({reached=true,cost=4,straight=true})
    local function jumper(selector,stick)
        jumping.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector=selector,stick=stick,movement=9,yaw=0})
    end
    jumper({0,0,1}); jumping.tick()
    for z=2,4 do jumper({0,0,z},true); jumping.tick(0.2) end
    jumper({0,0,4}); jumping.tick(0.2); jumping.tick(0.3)
    local routes=0
    for _,line in ipairs(jumping.spoken) do if line:find("Path length",1,true) then routes=routes+1 end end
    check(routes==0 and #rested>=1,"aiming at the ground, a resting place gets no walking route but the game's answer")
    fighter(nil); sel.tick()
    check(sel.nav.status().cursor[3]==0,"an enemy's turn, no selector: the cursor is the character again")
    -- Hidden, out of a fight: where the cursor rests, the light there when it changed, then who
    -- would see the character there or roll against its Stealth, by the game's rule.
    do
        local hid=fixture()
        local answer
        hid.host.stealthAt=function(point,items) return answer end
        local function settle(z)
            hid.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,z},stick=true})
            hid.tick()
            hid.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,aim={0,0,z}})
            hid.tick(0.5)
            return hid.spoken[#hid.spoken] or ""
        end
        answer={light=2,watchers={
            {name="Andorn",inSight=true,distance=8,darkvision=0},
            {name="Haseid",inSight=true,distance=1.5,darkvision=0},
            {name="Mari",inSight=false,distance=4,darkvision=12},
            {name="Barton",inSight=true,distance=10,darkvision=12}}}
        local said=settle(3)
        check(said=="Lightly Obscured, seen by Haseid, Barton, Stealth check, Andorn",
            "lightly obscured: inside darkvision or 2 m seen, else a Stealth check, unseen not named: "..said)
        answer={light=2,watchers={}}
        local count=#hid.spoken
        settle(5)
        check(#hid.spoken==count,"the same light and no one watching says nothing: "..tostring(hid.spoken[#hid.spoken]))
        answer={light=3,watchers={{name="Andorn",inSight=true,distance=8,darkvision=0},{name="Haseid",inSight=true,distance=1.5,darkvision=0}}}
        said=settle(7)
        check(said=="Heavily Obscured, Stealth check, Haseid","heavily obscured: only within darkvision, and then a roll: "..said)
        answer={light=1,watchers={{name="Andorn",inSight=true,distance=14,darkvision=0}}}
        said=settle(9)
        check(said=="Clear Area, seen by Andorn","a clear area is seen by anyone who sees the spot: "..said)
        answer=nil; settle(11)
        answer={light=1,watchers={}}
        said=settle(13)
        check(said=="Clear Area","after the character was not hidden, the light is said again: "..said)
    end
    -- Resting on the character itself asks for no path: the game has no route to the ground it
    -- stands on, and that was said as "No path to cursor" (heard 2026-12-04).
    local me=fixture()
    me.items[#me.items+1]={id="me",entity="player",name="Player",kind="allies",party=true,position={0,0,0},visible=true}
    me.route({reached=false})
    local function rest(z)
        me.actor({context="A/player",id="me",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector={0,0,z},stick=true,movement=9,yaw=0})
    end
    rest(3); me.tick(); me.tick(0.5); local mark=#me.spoken
    rest(0); me.tick(); me.tick(0.5)
    local onSelf={}
    for i=mark+1,#me.spoken do onSelf[#onSelf+1]=me.spoken[i] end
    check(#onSelf>0 and not table.concat(onSelf," / "):find("No path",1,true),
        "resting on the character asks for no path: "..table.concat(onSelf," / "))
    -- Back from the keyboard, a stick pushed before is forgotten: the game's own glide is not said.
    local back=fixture({action=function() return false end})
    back.route({reached=true,cost=3,straight=true})
    local function backAt(z,stick,keyboard)
        back.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=keyboard or false,
            selector={0,0,z},stick=stick,movement=9,yaw=0})
    end
    backAt(0); back.tick(); backAt(3,true); back.tick()
    backAt(3,nil,true); back.tick()
    local before=#back.spoken
    backAt(6); back.tick(); back.tick(0.5)
    check(#back.spoken==before,"back on the pad, a glide the stick did not make is not said: "..tostring(back.spoken[#back.spoken]))
    -- Aiming, the game jumps its selector onto the target it picks: the cursor stays where it
    -- was, as the keyboard's does while period chooses, and nothing is said for the jump.
    local aimCombat={action=function() return false end}
    local am=fixture(aimCombat)
    am.route({reached=true,cost=3,straight=true})
    local function selectorAt(z,stick)
        am.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector={0,0,z},stick=stick,movement=9,yaw=0})
    end
    selectorAt(0); am.tick(); selectorAt(3,true); am.tick(); selectorAt(3); am.tick(0.5)
    local heard=#am.spoken
    aimCombat.armed={name="Sacred Flame"}
    selectorAt(8); am.tick(); am.tick(0.5)
    check(am.nav.status().cursor[3]==3 and #am.spoken==heard,"aiming: the selector's jump moves no cursor and says nothing")
    -- A move the stick makes while aiming is followed and heard, as without an action.
    selectorAt(6,true); am.tick(); selectorAt(6); am.tick(0.5)
    check(am.nav.status().cursor[3]==6 and (am.spoken[#am.spoken] or ""):find("^Path length"),"aiming: the stick's own move is followed and heard")
    selectorAt(8); am.tick(); am.tick(0.5)
    heard=#am.spoken
    check(am.nav.status().cursor[3]==6,"and the selector's next jump on its own is not")
    aimCombat.armed=nil
    am.tick(); am.tick(0.5)
    check(am.nav.status().cursor[3]==8 and #am.spoken==heard,"the action done, the cursor joins the selector without a word")
    selectorAt(10,true); am.tick(); selectorAt(10); am.tick(0.5)
    check((am.spoken[#am.spoken] or ""):find("^Path length"),"and the stick is followed and heard again")
    -- The game moves its spot by itself: onto whoever acts, back to the character when our turn
    -- begins. The cursor goes along without a word (heard 2026-12-04: the character and "No
    -- path to cursor" over the turn and the combat log).
    heard=#am.spoken
    for z=9,1,-2 do selectorAt(z); am.tick(0.2) end
    am.tick(0.5)
    check(am.nav.status().cursor[3]==1 and #am.spoken==heard,"a move the stick did not make is followed without a word")
    selectorAt(4,true); am.tick(); selectorAt(4); am.tick(0.5)
    check(#am.spoken==heard+1 and (am.spoken[#am.spoken] or ""):find("^Path length"),"the stick's next move is said again")
    -- The stick at rest in a fight with nothing readied plants the planned spot (a11y-combat's
    -- planSpot): a reachable one is kept, one beyond the movement left is given up.
    local planned,cleared={},0
    local rests={}
    local planCombat={action=function() return false end,review=function() end,planSpot=function(p) planned[#planned+1]=p end,clearSpot=function() cleared=cleared+1 end,
        restAt=function(p) rests[#rests+1]=p end}
    local ps=fixture(planCombat)
    ps.route({reached=true,cost=3,straight=true})
    local function stickTo(z,stick)
        ps.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector={0,0,z},stick=stick,movement=9,yaw=0})
    end
    stickTo(0); ps.tick(); stickTo(4,true); ps.tick(); stickTo(4); ps.tick(0.5)
    check(#planned==1 and planned[1][3]==4,"the stick at rest plants the planned spot there")
    ps.route({reached=true,cost=12,straight=true})
    stickTo(7,true); ps.tick(); stickTo(7); ps.tick(0.5)
    check(#planned==1 and cleared>=1,"a spot beyond the movement left is no planned spot")
    planCombat.armed={name="Fire Bolt"}
    local before=#planned
    ps.route({reached=true,cost=3,straight=true})
    stickTo(2,true); ps.tick(); stickTo(2); ps.tick(0.5)
    check(#planned==before+1 and planned[#planned][3]==2,"with an action readied the stick at rest plants the spot too")
    check(rests[#rests] and rests[#rests][3]==2,"and each rest is handed to combat for an area readied (restAt)")
    -- With a planned spot in a fight, places are said from there, as the preview is.
    local spotCombat={action=function() return false end,review=function() end,spot={point={0,0,10}}}
    local sp=fixture(spotCombat)
    sp.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=true,yaw=0})
    sp.tick(); sp.tick(0.5)
    local doorLine
    for _=1,4 do sp.nav.action("next"); local last=sp.spoken[#sp.spoken] or ""; if last:find("^Door") then doorLine=last end end
    check(doorLine and doorLine:find("south",1,true),"the door 8 m south of the planned spot is said from there: "..tostring(doorLine))
    -- B and a flick of the left stick: one step of Shift+W, A, S, D, said the same way.
    local kb,fl=fixture(),fixture()
    fl.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,yaw=0})
    fl.tick(); kb.tick()
    local kbBefore,flBefore=#kb.spoken,#fl.spoken
    kb.key("W",1); fl.button("FLICK_UP","B")
    check(fl.spoken[flBefore+1]~=nil and fl.spoken[flBefore+1]==kb.spoken[kbBefore+1],
        "B + flick up says the cell as Shift+W does: "..tostring(fl.spoken[flBefore+1]))
    check(near(fl.nav.status().cursor[3],1.524) and near(kb.nav.status().cursor[3],1.524),"and steps the cursor one cell forward")
    fl.button("FLICK_UP_RIGHT","B")
    check(near(fl.nav.status().cursor[1],1.524) and near(fl.nav.status().cursor[3],3.048),"a diagonal flick steps one cell each way")
    fl.tick(0.5)
    check(near(fl.nav.status().cursor[3],3.048),"the stepped cursor stays while the game's spot stays put")
    fl.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,yaw=0,aim={6,0,0}})
    fl.tick()
    check(fl.nav.status().cursor[1]==6,"moving the view takes the cursor back to the game's spot")
    -- In a fight on our turn the game's hover is put on the stepped cell, so the game's A acts
    -- there; the path follows the cell readout instead of cutting it off.
    local st=fixture(); local hover,interrupts={}, {}
    st.host.aimPoint=function(p) hover[#hover+1]=p or false end
    st.host.speak=function(s,interrupt) st.spoken[#st.spoken+1]=s; interrupts[#st.spoken]=interrupt end
    st.route({reached=true,cost=1.5,straight=true})
    local function turn(selector,position)
        st.actor({context="A/player",position=position or {0,0,0},entity="player",name="Player",combat=true,keyboard=false,
            selector=selector,movement=9,yaw=0})
    end
    turn({0,0,0}); st.tick(); st.tick(0.5)
    local stBefore=#st.spoken
    st.button("FLICK_RIGHT","B"); st.tick(0.1)
    check(hover[#hover] and near(hover[#hover][1],1.524),"a flick in a fight puts the game's hover on the stepped cell")
    local last=st.spoken[#st.spoken] or ""
    check(#st.spoken==stBefore+2 and last:find("^Path length") and interrupts[#st.spoken]==false and interrupts[#st.spoken-1]==true,
        "the cell is said, then the path after it: "..last)
    turn({0,0,0},{1.5,0,0}); st.tick()
    check(hover[#hover]==false and st.nav.status().cursor[1]==0,"once the character walks, the hover and the cursor go back to the game")
    -- A screen over the world (a reaction, a dialogue) ends the stepped aim too.
    turn({0,0,0}); st.tick(); st.tick(0.5)
    st.button("FLICK_RIGHT","B"); st.tick(0.1)
    check(hover[#hover] and near(hover[#hover][1],1.524),"stepped again")
    st.actor(nil); st.tick()
    local count=#hover; st.tick()
    check(hover[count]==false and #hover==count,"a screen taking the world away gives the hover back, once")
    -- The object's menu aims at the object, so a stepped cell lets go first.
    turn({0,0,0}); st.tick(); st.tick(0.5)
    st.button("FLICK_RIGHT","B"); st.tick(0.1)
    st.host.contextMenu=function() return true end
    st.nav.action("menuReview")
    check(hover[#hover]==false,"the object's menu drops the stepped cell's aim")
    -- B + L3 is the keyboard's Home: the cursor to the scanner item. In a fight the game's hover
    -- goes a metre short of it, so the game's own A walks there (A on an ally does nothing);
    -- out of a fight the cursor only jumps, as Home does, and nothing walks.
    local wk=fixture(); local wkHover={}
    wk.host.aimPoint=function(p) wkHover[#wkHover+1]=p or false end
    for i=#wk.items,1,-1 do wk.items[i]=nil end
    wk.items[1]={id="ally",entity="ally",name="Ally",kind="allies",position={0,0,5},visible=true}
    wk.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
        selector={0,0,0},movement=9,yaw=0})
    wk.tick(); wk.tick(0.5); wk.nav.action("next")
    wk.button("LEFTSTICK","B"); wk.tick(0.1)
    local aimed=wkHover[#wkHover]
    check(aimed and near(aimed[3],4) and near(wk.nav.status().cursor[3],4),"B + L3 in a fight puts the game's hover a metre short of the item")
    check(table.concat(wk.spoken," / "):find("Cursor on Ally",1,true),"and says the cursor is on it")
    wk.tick(0.5)
    check(near(wk.nav.status().cursor[3],4) and wkHover[#wkHover]==aimed,"the cursor stays while the game's spot stays put")
    wk.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
        selector={2,0,0},movement=9,yaw=0}); wk.tick()
    check(wkHover[#wkHover]==false,"moving the stick gives the hover back to the game")
    local hoverCount=#wkHover
    wk.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=false,keyboard=false,yaw=0}); wk.tick()
    wk.button("LEFTSTICK","B"); wk.tick(0.1)
    check(near(wk.nav.status().cursor[3],5) and #wkHover==hoverCount and #wk.acted==0,"out of a fight the cursor only jumps onto the item")
    -- In a fight, ground at the item the game cannot walk to (an enemy on a gallery above)
    -- gives the end of the game's own route instead, said as the nearest reachable point.
    local up=fixture(); local upHover={}
    up.host.aimPoint=function(p) upHover[#upHover+1]=p or false end
    up.host.reach=function(_,to,_,target)
        if target=="archer" then return {reached=true,cost=6,destination={0,0,3}} end
        return {reached=false}
    end
    for i=#up.items,1,-1 do up.items[i]=nil end
    up.items[1]={id="archer",entity="archer",name="Archer",kind="enemies",position={0,0,7},visible=true}
    up.actor({context="A/player",position={0,0,0},entity="player",name="Player",combat=true,keyboard=false,
        selector={0,0,0},movement=9,yaw=0})
    up.tick(); up.tick(0.5); up.nav.action("next")
    up.button("LEFTSTICK","B"); up.tick(0.1)
    check(near(up.nav.status().cursor[3],2) and near(upHover[#upHover][3],2),
        "B + L3 on an enemy out of reach aims at the end of the game's route, a metre short")
    check(table.concat(up.spoken," / "):find("nearest reachable point",1,true),"and says it is the nearest reachable point")
    up.host.reach=function() return {reached=false} end
    up.button("LEFTSTICK","B"); up.tick(0.1)
    check(table.concat(up.spoken," / "):find("Cursor on Archer, no route",1,true),"with no route at all it says so: "..up.spoken[#up.spoken])
    local markersChord
    for _,entry in ipairs(Keys.padFor("dpad")) do if entry.id=="markers" then markersChord=entry.chord end end
    check(markersChord==Keys.padChord("LEFTSTICK","BACK"),"markers moved to Back + L3")
    -- Back + Y: status, or the aiming details while an action is readied.
    local calls={}
    local combat={action=function(id) calls[#calls+1]=id; return true end}
    local fight=fixture(combat)
    fight.button("Y","BACK"); check(calls[#calls]=="combatStatus","Back + Y is character status")
    combat.armed={name="Fire Bolt"}
    fight.button("Y","BACK"); check(calls[#calls]=="aimDetails","Back + Y is aiming details while an action is readied")
end
do
    -- A slow tick is logged with its parts, the command it ran and the scan that took the time;
    -- a fast tick logs nothing.
    local timed=fixture()
    local ms,lines=0,{}
    timed.host.clock=function() return ms end
    timed.host.timing=function(line) lines[#lines+1]=line end
    local scan=timed.host.scan
    timed.host.scan=function(...) ms=ms+30; return scan(...) end
    timed.tick(1)
    check(#lines==1 and lines[1]:find("^tick 30%.0 ms at ") and lines[1]:find("scans 30.0 x1",1,true),"a slow scan is logged: "..tostring(lines[1]))
    timed.host.scan=scan; lines={}
    timed.tick(0.02)
    check(#lines==0,"a fast tick logs nothing")
    timed.host.scan=function(...) ms=ms+25; return scan(...) end
    lines={}
    for _,entry in ipairs(Keys.padFor("dpad")) do if entry.id=="categoryNext" then timed.pad.queue[#timed.pad.queue+1]={timed.pad.context,entry.chord} end end
    timed.tick(0.02)
    check(#lines==1 and lines[1]:find("commands 25.0 x1 (categoryNext)",1,true) and lines[1]:find("forced",1,true),
        "a category switch names its command and its forced scan: "..tostring(lines[1]))
end
do
    -- Hazard sounds under the cursor: crossing onto fire plays the hazard sound, crossing off
    -- it the same lower, and coming to rest on it plays it once more. No loop, nothing spoken.
    local h=fixture()
    h.host.hazardAt=function(p) return (p[3]>1 and p[3]<2 or p[3]>3) and "Fire" or nil end
    local function hazards() local out={}; for _,c in ipairs(h.cues) do if c.name=="hazard-zone" then out[#out+1]=c end end return out end
    h.key("C"); local said=#h.spoken; h.hold("W")
    while h.nav.cursor[3]<2.6 do h.tick() end
    local crossed=hazards()
    check(#crossed==2 and crossed[1].pitch==1 and crossed[2].pitch<1,"crossing a strip of fire plays the hazard sound on, and lower off: "..#crossed)
    check(#h.spoken==said,"nothing is spoken while crossing it: "..tostring(h.spoken[#h.spoken]))
    while h.nav.cursor[3]<6 do h.tick() end
    h.unhold(); for _=1,20 do h.tick() end
    local rested=hazards()
    check(#rested==4 and rested[4].pitch==1,"stopping on fire plays it once more: "..#rested)
    h.nav.config.hazardCues=false; h.hold("S")
    while h.nav.cursor[3]>0.5 do h.tick() end
    check(#hazards()==4,"with the setting off nothing plays")
end
do
    -- Footsteps under the cursor, off by default: one of the game's steps on the ground's
    -- material each 0.75 m of travel, none while the character itself walks.
    local f=fixture(); local steps={}
    local grassFrom=math.huge
    f.host.groundMaterial=function(p) return p[3]<grassFrom and "Stone" or "Grass" end
    f.host.footstep=function(m,level) steps[#steps+1]=m; f.level=level; return true end
    f.key("C"); f.hold("W"); for _=1,30 do f.tick() end
    check(#steps==0,"footsteps are off by default")
    f.unhold(); f.nav.config.footsteps=true
    local z=f.nav.cursor[3]; grassFrom=z+2; f.hold("W")
    while f.nav.cursor[3]<z+3.4 do f.tick() end
    check(#steps==4 and steps[1]=="Stone" and steps[4]=="Grass","a step each 0.75 m, on the material under the cursor: "..table.concat(steps,", "))
    f.unhold(); local n=#steps; f.hold("W")
    for _=1,30 do f.tick(); local a=f.host.context(); a.position={a.position[1],0,a.position[3]+0.1} end
    check(#steps==n,"silent while the character itself walks")
    local logged; for _,d in ipairs(f.diagnostics) do if d.kind=="footstep" then logged=d.data.detail end end
    check(logged and logged.material=="Grass" and logged.level=="Medium","each change of material is logged with the loudness")
end
-- U and Shift+U: who is around, as groups, from the scanner's people (a11y-world-field). Out of
-- a fight too; a creature seen earlier is not counted.
do
    local PLURAL={enemy="enemies",ally="allies"}
    local function plural(count,_,word) return count.." "..(count==1 and word or PLURAL[word] or word.."s") end
    local f=fixture(); f.host.plural=plural
    local add=function(item) item.visible=true; f.items[#f.items+1]=item end
    add({id="gob1",entity="gob1",name="Goblin",kind="enemies",position={0,0,8}})
    add({id="gob2",entity="gob2",name="Goblin",kind="enemies",position={1,0,8}})
    add({id="lae",entity="lae",name="Lae'zel",kind="allies",party=true,position={1,0,1}})
    add({id="old",entity="old",name="Ghoul",kind="enemies",remembered=true,position={0,0,-5}})
    f.key("U")
    check(f.spoken[#f.spoken]=="3 enemies, 2 allies. Party together. Upper here, above. 2 Goblin close north",
        "U says the field: "..f.spoken[#f.spoken])
    local logged; for _,d in ipairs(f.diagnostics) do if d.kind=="field-summary" then logged=d.data.detail end end
    check(logged and #logged.people==5 and logged.said==f.spoken[#f.spoken],"U logs every person counted and where")
    f.key("U",1)
    check(f.nav.menu and f.spoken[#f.spoken]=="3 enemies, 2 allies, 1 of 4","Shift+U opens the list on the counts: "..f.spoken[#f.spoken])
    f.key("DOWN"); check(f.spoken[#f.spoken]=="Party together, 2 of 4","then the party: "..f.spoken[#f.spoken])
    f.key("END"); local cues=#f.cues
    check(f.spoken[#f.spoken]=="2 Goblin, 8.0 metres north, 1.0 metres across, 4 of 4","then each group in metres: "..f.spoken[#f.spoken])
    f.key("UP"); check(#f.cues>cues,"a group's line pings it")
    f.key("DOWN"); f.key("RETURN")
    check(f.spoken[#f.spoken]=="Goblin, north, 8.0 metres, 1 of 2","Enter opens a group into its members: "..f.spoken[#f.spoken])
    f.key("ESCAPE"); check(f.nav.menu and f.spoken[#f.spoken]:find("^2 Goblin") and f.spoken[#f.spoken]:find("4 of 4$"),
        "Escape goes back to the groups: "..f.spoken[#f.spoken])
    f.key("RETURN"); f.key("DOWN"); f.key("RETURN")
    check(not f.nav.menu and f.nav.selected=="gob2" and f.spoken[#f.spoken]:find("^Goblin"),"Enter on a member chooses it in the scanner")
    f.key("U",1); f.key("ESCAPE")
    check(not f.nav.menu and f.spoken[#f.spoken]=="List closed","Escape closes the list")
    -- Said from the cursor when it stands away from the character.
    f.key("C"); f.nav.cursor={0,0,20}; f.key("U")
    check(f.spoken[#f.spoken]:find("^From the cursor: 3 enemies, 2 allies%. Party together%."),"from the cursor: "..f.spoken[#f.spoken])
    -- The settings menu is the same menu, unchanged.
    f.key("M",3); check(f.spoken[#f.spoken]:find(", 1 of ",1,true) and not f.spoken[#f.spoken]:find("enemies",1,true),"settings still open as settings")
    f.key("ESCAPE"); check(f.spoken[#f.spoken]=="Mod settings closed","and close as settings")
    -- The party from the game's own list, wherever its members stand: Gale, 60 m off and out of
    -- the scanner's range, is apart; her line in the list is said from the character, and Enter
    -- on the counts or on a member with no scanner item says the line again.
    f.key("C")
    f.host.party=function() return {{id="lae",name="Lae'zel",position={1,0,1}},{id="gale",name="Gale",position={0,0,60}}} end
    f.key("U")
    check(f.spoken[#f.spoken]=="3 enemies, 3 allies. Party together, except Gale far north. Upper here, above. 2 Goblin close north",
        "the party from the game's list: "..f.spoken[#f.spoken])
    f.key("U",1); f.key("RETURN")
    check(f.nav.menu and f.spoken[#f.spoken]=="3 enemies, 3 allies, 1 of 4","Enter on the counts says them again: "..f.spoken[#f.spoken])
    f.key("DOWN"); f.key("RETURN")
    check(f.spoken[#f.spoken]=="Lae'zel, northeast, 1.4 metres, 1 of 2","the party's members, from the character: "..f.spoken[#f.spoken])
    f.key("DOWN"); f.key("RETURN")
    check(f.nav.menu and f.spoken[#f.spoken]=="Gale, north, 60.0 metres, 2 of 2","Enter on a member out of range says it again: "..f.spoken[#f.spoken])
    f.key("ESCAPE"); f.key("ESCAPE"); f.host.party=nil
    local alone=fixture(); alone.host.plural=plural; for i=#alone.items,1,-1 do if alone.items[i].kind=="enemies" then table.remove(alone.items,i) end end
    alone.key("U"); check(alone.spoken[#alone.spoken]=="Nobody around","alone: "..alone.spoken[#alone.spoken])
end
print("World navigation: "..checks.." cursor, floor, scanner, action, audio and binding checks passed")
