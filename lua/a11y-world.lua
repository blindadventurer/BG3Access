-- Altered Lua port of Wrath Access's exploration cursor, scanner and overlays.
-- Original design/code: Bradley Renshaw (2026), zlib; license in assets/world-navigation/.
-- Game queries/actions are injected: this module owns no engine pointers.
local M={}
local defaults={speed=4.572,step=1.524,range=40,sonarRange=12,wallRange=4.572,
    volume=0.6,walls="continuous",sonar="continuous",slope=true,wallSlide=false,
    primary="continuous",units="metres",padChords=true,padLayout="dpad",hideLooted=true,hideFurnishings=true,hideTargetless=false,questHelp="hints",placeNames=false,
    rememberSeen=true,marks=true,usePassages=true,autoJump=true,bindings={},radarSounds={},northUp=true,sayLit=false,hazardCues=true,footsteps=false,footstepVolume="medium"}
-- The quest helper, from what a sighted player sees to being led: see h.questHelp in
-- a11y-world-host. "hints" is where the old "Story item hints" (on) stood. The ids are kept
-- for saved configs; the player hears "guide" as "help" and "lead" as "guide" (Russian
-- "помощь" and "проводник", the player's name for it, 2026-11-28).
local QUEST_HELP={"off","hints","guide","lead"}
-- The audio glossary (mod settings): how long after Enter its sound starts, and how long the
-- sound player is kept on for it (the longest clip, a wall tone, is 3 s).
local SAMPLE_WAIT,SAMPLE_HOLD=0.5,3.5
-- How long the pad's cursor must stand still to count as settled (its readings are 0.2 s apart).
local PAD_SETTLE=0.45
-- How far short of a scanner item the pad's cursor stands in a fight (B + L3), so the game's A
-- walks there instead of acting on the item.
local PAD_SHORT=1
local categories={
    {id="all",label="Everything",subs={"all"}},
    -- The game's own quest markers (what its map draws), at any distance.
    {id="quests",label="Quest targets",subs={"all"}},
    -- The player's own marks (Ctrl+Shift+B), kept per level.
    {id="marks",label="Marks",subs={"all"}},
    {id="characters",label="Characters",subs={"all","enemies","allies","neutrals"}},
    -- Bodies are searched as containers are, so they are listed with them, not with the living
    -- (the player's choice, 2026-12-07).
    {id="objects",label="Interactables",subs={"all","containers","corpses","objects","furniture","searched"}},
    -- Doors and ways out live only here and on V: the exits of the cursor's room.
    {id="exits",label="Exits",subs={"all"}},
    {id="items",label="Items",subs={"all","items","tableware"}},
    {id="hazards",label="Hazards",subs={"all","hazards","traps"}},
    {id="markers",label="Points of interest",subs={"all","markers"}},
    -- "places": the level's named places not yet explored (a11y-world-host h.unexploredPlaces).
    {id="unexplored",label="Unexplored",subs={"all","unexplored","places"}},
}
local characterKinds={enemies=true,allies=true,neutrals=true}
local objectKinds={containers=true,corpses=true,objects=true}
local function copy(p) return {p[1],p[2],p[3]} end
-- The footstep volume setting's values and the levels of the footstep bank's events
-- (a11y-world-host h.footstep).
local FOOTSTEP_LEVELS={veryQuiet="VeryQuiet",quiet="Quiet",medium="Medium"}
local function distance(a,b) return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2) end
local function same(a,b) return a and b and distance(a,b)<0.001 end
local function matches(kind,cat)
    return cat=="all" or cat==kind or cat=="characters" and characterKinds[kind]
        or cat=="objects" and objectKinds[kind] or cat=="hazards" and (kind=="hazards" or kind=="traps")
        or cat=="markers" and kind=="markers"
end
-- "exits" are the ways out of the cursor's room (doors, ladders, gaps), as V in WrathAccess.
-- Furniture and tableware the setting sets aside (item.aside) are in no list but their own
-- subcategory, which rebuild fills from item.clutter. Searched empty containers and bodies the
-- setting hides (n.looted) have theirs too, "searched", under Interactables.
local clutterKinds={furniture=true,tableware=true}
local function itemMatches(item,cat)
    if item.aside then return false end
    if cat=="exits" then return item.roomExit==true end
    -- A quest is one row in Quest targets and nowhere else (its targets live inside it).
    if item.questRow or cat=="quests" then return cat=="quests" and item.questRow==true end
    -- An unexplored place is far off by nature: in the Unexplored category only.
    if item.placeRow then return cat=="unexplored" end
    return matches(item.kind,cat) or cat=="markers" and item.poi==true
end
-- combat (optional, a11y-combat.lua): sees each announced creature (aiming) and gets the
-- first refusal of every action (combat keys; I, Enter and Backspace while aiming).
-- field (optional, a11y-world-field.lua): who is around, as groups (U and Shift+U).
function M.new(host,keys,audio,combat,field)
    local n={enabled=true,items={},view={},selected=nil,category=1,subcategory=1,held={},
        facing=0,overlay="continuous",lastScan=-math.huge,lastTime=nil,stepAt=0,serial=0,menu=nil,questTarget={}}
    n.config={}
    local saved=host.loadConfig() or {}
    for key,value in pairs(defaults) do n.config[key]=value end
    for key,value in pairs(saved) do
        if type(value)==type(defaults[key]) then n.config[key]=value end
    end
    for key,bounds in pairs({speed={0.5,15},step={0.15,5},range={5,100},sonarRange={2,50},wallRange={1,12},volume={0,1}}) do
        local value=n.config[key]
        n.config[key]=type(value)=="number" and value==value and math.max(bounds[1],math.min(bounds[2],value)) or defaults[key]
    end
    for _,key in ipairs({"walls","sonar"}) do
        if n.config[key]~="off" and n.config[key]~="moving" and n.config[key]~="continuous"
            and not (key=="walls" and n.config[key]=="changes") then n.config[key]="continuous" end
    end
    if n.config.primary~="continuous" and n.config.primary~="steps" then n.config.primary="continuous" end
    -- Saved before the helper existed: "Story item hints" off becomes helper off.
    if saved.questHelp==nil and saved.storyHints==false then n.config.questHelp="off" end
    local knownHelp=false
    for _,v in ipairs(QUEST_HELP) do if v==n.config.questHelp then knownHelp=true end end
    if not knownHelp then n.config.questHelp=defaults.questHelp end
    if n.config.units~="metres" and n.config.units~="feet" then n.config.units="metres" end
    if n.config.padLayout~="dpad" and n.config.padLayout~="chords" then n.config.padLayout="dpad" end
    if not FOOTSTEP_LEVELS[n.config.footstepVolume] then n.config.footstepVolume=defaults.footstepVolume end
    n.overlay=n.config.primary
    -- The off switch is the extender's, for the graph's pad chords too: apply the saved setting
    -- when the layer starts, not only once the world first has a character.
    if host.padEnabled then n.padEnabled=n.config.padChords; host.padEnabled(n.padEnabled) end
    n.bindings,n.keymap=keys.build(n.config.bindings)
    if not n.bindings then n.config.bindings={}; n.bindings,n.keymap=assert(keys.build()) end
    n.padMenu={}
    for button,key in pairs(keys.padMenu or {}) do n.padMenu[keys.padChord(button)]=keys.chord(key) end
    n.audio=audio.new(host)
    -- Where a slow frame goes. The d-pad lagged on 2026-12-06: the world tick ran 50 ms or more
    -- some 39 times a minute, a category switch 51 to 78 ms, and the log could not say which part
    -- of the tick took it. Each part of a tick is timed; a tick over SLOW_MS is logged whole,
    -- with every part, every command it ran, every scan and every diagnostic record. Nothing is
    -- built for a fast tick but the laps.
    local SLOW_MS=20
    local watch
    local function clock() return host.clock and host.clock() or host.time()*1000 end
    local function lap(name)
        if not watch then return end
        local now=clock()
        watch.parts[#watch.parts+1]={name,now-watch.last}; watch.last=now
    end
    local function tally(field,ms,label)
        if not watch then return end
        local t=watch[field] or {ms=0,count=0,labels={}}; watch[field]=t
        t.ms=t.ms+ms; t.count=t.count+1; if label then t.labels[#t.labels+1]=label end
    end
    local function report()
        local w=watch; watch=nil
        if not w or not host.timing then return end
        local total=clock()-w.start
        if total<SLOW_MS then return end
        local out={}
        for _,part in ipairs(w.parts) do
            if part[2]>=0.5 then out[#out+1]=string.format("%s %.1f",part[1],part[2]) end
        end
        if w.contextParts then out[#out+1]="context parts ["..w.contextParts.."]" end
        for _,field in ipairs({"commands","scans","rebuilds","diagnostics"}) do
            local t=w[field]
            if t then
                out[#out+1]=string.format("%s %.1f x%d%s",field,t.ms,t.count,#t.labels>0 and " ("..table.concat(t.labels,", ")..")" or "")
            end
        end
        host.timing(string.format("tick %.1f ms at %.2f s, items %d: %s",total,host.time(),#n.items,table.concat(out,"; ")))
    end
    local function diagnose(kind,data)
        if not host.diagnostic then return end
        local started=clock()
        host.diagnostic(kind,{detail=data,state=n.status(),
            actor=n.actor and {id=n.actor.id,name=n.actor.name,position=copy(n.actor.position),combat=n.actor.combat},
            game=host.status and host.status(),surface=host.lastSurface,path=host.lastPath})
        tally("diagnostics",clock()-started,kind)
    end
    local function T(key, fallback) return host.translate(key, fallback) end
    local function E(value) return T("World" .. value, value) end
    local function F(key, fallback, ...) return host.format(key, fallback, ...) end
    local function speak(text,interrupt) if text and text~="" then host.speak(text,interrupt~=false) end end
    local function length(value)
        return string.format("%.1f %s",n.config.units=="feet" and value/0.3048 or value,E(n.config.units))
    end
    -- The hazard a route meets (host.hazardOnRoute), said after the route: the one it ends in,
    -- else the first it crosses and how far on; "" for a clean route.
    local function hazardPart(hazard)
        if not hazard then return "" end
        if hazard.ends then return ", "..F("HazardAtRouteEnd", "ends in %s",hazard.name) end
        return ", "..F("HazardOnRoute", "on the way: %s, in %s",hazard.name,length(hazard.at))
    end
    -- Hidden, where the cursor rests: the light there when it differs from the last spot said
    -- (the game's own words, the sun on a sighted player's cursor), then who would notice the
    -- character there. The rule is the game's, in its own Hide and obscurity tooltips and its
    -- sight setup (docs/world-navigation.md, "Hidden"): in a clear area a creature that sees the
    -- spot sees the character; lightly obscured, it rolls against Stealth, unless the spot is
    -- within its darkvision (at least 2 m for every creature), where it sees it; heavily
    -- obscured, only within its darkvision, and then with a Stealth roll. Nothing about a spot
    -- no one sees. No odds: what the roll is made against is not known yet.
    local LIGHT={"ha1abb758gd2ebg44c4gbe30g9861a7cd29bc","h93ccabd3gd59cg472fg89f6g00be555f328e","h743922a5g69b3g43bdga085gde1265c94ede"}
    local LIGHT_FALLBACK={"Clear Area","Lightly Obscured","Heavily Obscured"}
    local DETECTION_FLOOR=2
    local function noticed(watcher,light)
        if not watcher.inSight or not light then return nil end
        local close=watcher.distance<=math.max(watcher.darkvision or 0,DETECTION_FLOOR)
        if light==1 then return "seen" end
        if light==2 then return close and "seen" or "check" end
        if light==3 and close then return "check" end
    end
    local function stealthText(stealth)
        local parts={}
        if stealth.light and LIGHT[stealth.light] and stealth.light~=n.stealthLight then
            parts[#parts+1]=T(LIGHT[stealth.light],LIGHT_FALLBACK[stealth.light])
        end
        n.stealthLight=stealth.light
        local seen,check={},{}
        for _,w in ipairs(stealth.watchers or {}) do
            local outcome=noticed(w,stealth.light)
            if outcome=="seen" then seen[#seen+1]=w.name elseif outcome=="check" then check[#check+1]=w.name end
        end
        if #seen>0 then parts[#parts+1]=F("StealthSeenBy","seen by %s",table.concat(seen,", ")) end
        if #check>0 then parts[#parts+1]=F("StealthCheckBy","Stealth check, %s",table.concat(check,", ")) end
        return #parts>0 and table.concat(parts,", ") or nil
    end
    -- In a fight with a planned spot (a11y-combat's planSpot), places are said from there, as
    -- the preview is: the game swings its selector back to the character while aiming, and the
    -- distances were from where the character stood (heard 2026-12-05).
    local COMPASS={"north","northeast","east","southeast","south","southwest","west","northwest"}
    local function compass(yaw) return E(COMPASS[math.floor((yaw+22.5)/45)%8+1]) end
    local function spatialFrom()
        local spot=n.actor and n.actor.combat and combat and combat.spot and combat.spot.point
        if spot then return spot,true end
        return n.cursor,false
    end
    local function spatial(point,reference)
        reference=reference or spatialFrom()
        local dx,dz=point[1]-reference[1],point[3]-reference[3]
        local yaw=(math.atan(dx,dz)*180/math.pi)%360
        local horizontal=math.sqrt(dx*dx+dz*dz)
        local bearing=horizontal<0.1 and T("Here", "here") or compass(yaw)
        local dy=point[2]-reference[2]
        local vertical=math.abs(dy)>0.8 and (", "..(dy>0 and T("Above", "above") or T("Below", "below")).." "..length(math.abs(dy))) or ""
        return bearing..", "..length(horizontal)..vertical
    end
    local function selected()
        for _,item in ipairs(n.items) do if item.id==n.selected then return item end end
        for _,item in ipairs(n.looted or {}) do if item.id==n.selected then return item end end
    end
    local function rebuild()
        local started=clock()
        n.view={}; local cat=categories[n.category]; local sub=cat.subs[n.subcategory]
        -- The sonar plays the party only where the player is looking for it (a11y-world-audio).
        n.partyAudible=cat.id=="characters" and (sub=="all" or sub=="allies")
        for _,item in ipairs(n.items) do
            -- A subcategory is one kind; "objects" and "hazards" are also category names that
            -- would take in every interactable or trap.
            -- Furniture and tableware: their own subcategory lists them, set aside or not.
            if clutterKinds[sub] then
                if item.clutter==sub then n.view[#n.view+1]=item end
            elseif sub=="searched" then -- n.looted fills it, below
            else
                local inSub=sub=="all" or item.kind==sub or sub=="markers" and item.poi==true
                if itemMatches(item,cat.id) and inSub then n.view[#n.view+1]=item end
            end
        end
        -- Searched and empty: out of every other list, here alone, so a body or chest already
        -- emptied can still be found (2026-12-07: a looted drow, heard only when the cursor
        -- passed over it). With the setting off there are none, and switch passes it over.
        if sub=="searched" then
            for _,item in ipairs(n.looted or {}) do
                if matches(item.kind,cat.id) then n.view[#n.view+1]=item end
            end
        end
        -- Followed quests first, then the journal's own order (main story, then its section's
        -- priority), then nearest. Other story items come last.
        if cat.id=="quests" then
            table.sort(n.view,function(a,b)
                if (a.followed==true)~=(b.followed==true) then return a.followed==true end
                if (a.main==true)~=(b.main==true) then return a.main==true end
                if (a.rank or 0)~=(b.rank or 0) then return (a.rank or 0)>(b.rank or 0) end
                return a.distance<b.distance
            end)
        end
        tally("rebuilds",clock()-started)
    end
    local function refresh(now,force)
        if not force and now-n.lastScan<0.4 then return end
        n.lastScan=now
        local started=clock()
        local found=host.scan(n.cursor,n.config.range,n.actor,n.config)
        tally("scans",clock()-started,(force and "forced " or "")..(found and #found or 0)
            ..(host.scanParts and " ["..host.scanParts.."]" or ""))
        n.scanAvailable=found~=nil; n.items=found or {}
        local unique,seen,out,hidden={},{},{},{}
        for _,item in ipairs(n.items) do
            -- A container or body the game marks "Empty" (opened, nothing left) is done with;
            -- the player asked not to step through them again (setting, on by default).
            local looted=n.config.hideLooted and (item.contents=="empty" or item.contents=="none")
                and (item.kind=="containers" or item.kind=="corpses")
            -- A quest the game marks nothing for on this level or another: in a fight, or offered
            -- only the nearest unexplored place, the same for every such quest. A player who wants
            -- Quest targets to list only quests to walk to hides them (setting, off by default).
            local targetless=n.config.hideTargetless and item.questRow and not item.storyRow
                and (item.noTarget~=nil or #(item.targets or {})==0)
            -- Furniture and tableware (the host's clutter mark) are set aside from every list,
            -- Everything too, and kept in their own subcategory: in the chapel of the Overgrown
            -- Ruins they were most of what was listed (2026-12-04). They stay in the scanner, so the
            -- cursor still names them and an action still reaches one. A story mark or the game's
            -- map marker keeps one in the lists.
            item.aside=n.config.hideFurnishings and item.clutter~=nil and not item.story
                and not item.storyInside and not item.poi or nil
            if item.visible==true and item.id and item.position and not seen[item.id] and not targetless then
                seen[item.id]=true; unique[item.id]=true; item.distance=distance(n.cursor,item.position)
                if looted then hidden[#hidden+1]=item else out[#out+1]=item end
            end
        end
        -- Kept aside, not stepped through: the game's own target can still land on one.
        n.items,n.looted=out,hidden
        local function nearest(a,b) return a.distance==b.distance and tostring(a.id)<tostring(b.id) or a.distance<b.distance end
        table.sort(n.items,nearest); table.sort(n.looted,nearest)
        if n.selected and not unique[n.selected] then n.selected=nil end
        rebuild()
        -- A trap the party has just found (the game shows one once a check spots it), said once
        -- with its place; a walk the mod started stops (n.danger), as a sighted player stops at
        -- the red outline.
        n.trapsSaid=n.trapsSaid or {}
        for _,item in ipairs(n.items) do
            if item.kind=="traps" and not item.remembered and not n.trapsSaid[item.id] and n.actor and n.danger
                and distance(item.position,n.actor.position)<=20 then
                n.trapsSaid[item.id]=true
                local stopped=n.danger(now)
                speak((stopped and (T("HarmWalkStopped", "Walk stopped")..". ") or "")
                    ..F("TrapFound", "Trap: %s, %s",item.name,spatial(item.position,n.actor.position)),false)
            end
        end
    end
    -- prefix (a category name) is said in the same utterance, so the first object does not
    -- interrupt it.
    local function lead(prefix,text) return prefix and (prefix..", "..text) or text end
    -- The target a quest row stands for: the one picked with Shift+Page Up/Down, else its first.
    -- The game's route to a target, or to the walkable ground nearest it (host.reach).
    local function reach(...) return (host.reach or host.path)(...) end
    local function activeTarget(item)
        if not item or not item.questRow then return item end
        local list=item.targets or {}
        if #list==0 then return nil end
        local want=n.questTarget[item.id]
        for i,t in ipairs(list) do if t.id==want then return t,i end end
        return list[1],1
    end
    -- A door the character cannot open on the only way (host.doorOnWay): named and said locked
    -- once seen, else "a shut door", with how far along the way it stands.
    local function doorText(door)
        if door.name and door.locked then return F("RouteDoorLocked","route through a locked door, %s, %s to it",door.name,length(door.along)) end
        if door.name then return F("RouteDoorNamed","route through a shut door, %s, %s to it",door.name,length(door.along)) end
        return F("RouteDoor","route through a shut door, %s to it",length(door.along))
    end
    -- A route through a passage (a hatch, a stone door: the game walks it on a move order):
    -- named by what the party has seen there, else "a passage".
    local function passagePart(route)
        local first=route and route.passages and route.passages[1]
        if not first then return "" end
        local name=host.passageName and host.passageName(first.id)
        return ", "..(name and F("RouteThroughPassageNamed","through %s",name) or T("RouteThroughPassage","through a passage"))
    end
    local function routeText(t)
        if not n.actor then return "" end
        -- Said, not walked: a kept answer serves (host.keptRoute).
        local route=host.keptRoute and host.keptRoute("reach",n.actor.position,t.position,n.actor.entity,nil,t.near)
            or reach(n.actor.position,t.position,n.actor.entity,nil,t.near)
        if route and route.reached then
            local text=", "..F("RouteLength","route %s",length(route.cost))
            if (route.ladders or 0)>0 then text=text..", "..host.plural(route.ladders,"Ladder","ladder") end
            return text..passagePart(route)
        end
        local door=host.doorOnWay and host.doorOnWay(n.actor.position,t.position,n.actor.entity,nil,t.near)
        if door then return ", "..doorText(door) end
        return ", "..T("NoRoute","no route")
    end
    -- One target of a quest: its name, what the story wants done with it, the game's route
    -- and where it is. A story item in a chest or on a body arrives as that chest or body to
    -- search (a11y-world-host), so what lies inside is never said.
    local function targetText(t)
        -- A target on another level (goal 4): where it is, then the way: a found shrine to
        -- travel to (no route here), or the way out toward it.
        if t.otherLevel then
            local where=t.area and F("QuestOtherAreaNamed", "target in %s", t.area) or T("QuestOtherArea", "target in another area")
            if t.travel then return where..", "..t.name end
            return where..", "..t.name..routeText(t)..", "..spatial(t.position)
        end
        local text=t.name
        if t.storyTarget then text=text..", "..T("h489da407g8c63g442bgb59dg4f13763ceedd", "story item") end
        if t.act then text=text..", "..T("QuestAct"..t.act, t.act) end
        return text..routeText(t)..", "..spatial(t.position)
    end
    -- What a quest with no target here says (goal 5): the fight first, then the map.
    local function noTargetText(item)
        if item and item.noTarget=="combat" then return T("QuestFightFirst", "Fight; when it is quiet, a target will appear") end
        if item and item.noTarget=="explored" then
            return T("QuestAllExplored", "No target on the map, and this level is explored: look in the journal")
        end
        return T("NoQuestTarget", "no target on this level")
    end
    local function describeQuest(item,index,count,prefix)
        local text=item.name
        if item.followed then text=T("QuestFollowedMark", "followed")..", "..text end
        if item.objective then text=text..", "..item.objective end
        local t,i=activeTarget(item)
        if t then
            text=text..". "..(t.explore and (T("QuestNoMapTarget", "No target on the map")..", ") or "")..targetText(t)
            if #item.targets>1 then text=text..", "..F("TargetOf", "target %s of %s", i, #item.targets) end
        else text=text..". "..noTargetText(item) end
        if index then text=text..", "..F("PositionOf", "%s of %s", index, count) end
        speak(lead(prefix,text))
        if t then n.audio.review(t,n) end
    end
    -- listed: the kind the list being stepped through is made of (a subcategory, or comma's
    -- allies); its name is not said again on every entry. Nor is "allies" on a party member.
    local function describe(item,index,count,prefix,listed,noCue)
        if not item then speak(lead(prefix,T("NothingSelected", "Nothing selected"))); return end
        if item.questRow then return describeQuest(item,index,count,prefix) end
        if host.recheck then host.recheck(item) end
        local text=item.name
        if not item.party and not item.placeRow and item.kind~=listed then text=text..", "..E(item.kind) end
        -- Seen before and out of sight now: its place is where it was last seen.
        if item.remembered then text=text..", "..T("SeenEarlier", "seen earlier") end
        -- State as a sighted player sees it (open, closed or locked, empty), before the position
        -- so it is heard with the name it belongs to. One word: a locked door is closed, and an
        -- open one is open whatever its lock says. "Open" is our own word: the game's handle for
        -- it is the button, which German reads as "Öffnen", an order to open a door already
        -- open (heard 2026-12-08).
        if item.open then text=text..", "..T("OpenState", "open")
        elseif item.locked then text=text..", "..T("h4dd067fegad9dg4b14gbb92g7e0633b95bbe", "locked")
        elseif item.closed then text=text..", "..T("h45dd6ce3g3693g410dga878g190758499fbb", "closed") end
        -- What else a sighted player sees on it (docs/world-navigation.md, object state): where a
        -- lever, button or plate stands, a flame (only with sayLit: every torch would have it),
        -- a visible effect in the game's name or ours, and the facing of what the story turned.
        if item.switch then
            text=text..", "..(item.switch=="on" and T("On", "on") or item.switch=="off" and T("Off", "off")
                or T("SwitchMoving", "moving"))
        end
        if item.lit and n.config.sayLit then text=text..", "..T("LitState", "lit") end
        if item.effects then text=text..", "..table.concat(item.effects,", ") end
        if item.glow then text=text..", "..T("Glowing", "glowing")
        elseif item.effect then text=text..", "..T("VisibleEffect", "with a visible effect") end
        if item.facing then text=text..", "..F("FacingTo", "facing %s", E(item.facing)) end
        if item.leads then text=text..", "..item.leads end
        if item.contents=="empty" then text=text..", "..T("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty")
        elseif item.contents=="unsearched" then text=text..", "..T("NotSearched", "not searched")
        elseif item.contents=="none" then text=text..", "..T("NothingToSearch", "nothing to search") end
        -- The game's story-item flag, on an item in sight. A body or chest holding one is not
        -- marked: its contents are hidden until searched (no-spoilers rule, 2026-11-30).
        if n.config.questHelp~="off" and item.story then
            text=text..", "..T("h489da407g8c63g442bgb59dg4f13763ceedd", "story item")
        end
        text=text..", "..spatial(item.position)
        if item.breakable then text=text..", "..T("Breakable", "can be broken") end
        -- A downed creature has no health said (record leaves it out): its state is the game's own
        -- status in the effects below ("Sterbend"), not a word of ours from its 0, which said it
        -- twice beside the status (heard 2026-12-10: "Sterbend, Bedroht, Sterbend").
        if item.health then text=text..", "..T("Health", "health").." "..item.health end
        -- A creature's effects after its health, as the target panel shows them under its bar.
        if item.statuses then text=text..", "..table.concat(item.statuses,", ") end
        if item.concentration then text=text..", "..T("CombatConcentration", "concentration")..", "..item.concentration end
        if index then text=text..", "..F("PositionOf", "%s of %s", index, count) end
        speak(lead(prefix,text)); if not noCue then n.audio.review(item,n) end
        if combat then combat.review(item) end
    end
    local function browse(dir,group,prefix,scanned)
        if not scanned then refresh(host.time(),true) end
        if not n.scanAvailable then speak(lead(prefix,T("WorldVisibilityUnavailable", "World visibility unavailable"))); return end
        local list=n.view
        -- A group key reviews what is near; the unexplored places stay in their subcategory.
        if group then list={}; for _,item in ipairs(n.items) do if itemMatches(item,group) and not item.placeRow then list[#list+1]=item end end end
        if #list==0 then
            if group=="exits" then
                speak(lead(prefix,host.roomAt and host.roomAt(n.cursor) and T("NoExitsFromThisRoom", "No exits from this room")
                    or T("NoRoomMapYet", "No room map yet")))
            else speak(lead(prefix,T("NoObjectsInThisCategory", "No objects in this category"))) end
            return
        end
        -- A tour keeps the order the list had when browsing began, so walking or moving the
        -- cursor between presses neither skips nor repeats an object (2026-11-30): what left
        -- the list drops out of the tour, what came in joins at its end. A new category, a
        -- recentre, or a press with nothing selected starts the tour again, nearest first.
        local tourKey=group or (n.category..":"..n.subcategory)
        local present={}
        for _,item in ipairs(list) do present[item.id]=item end
        local anchor=n.selected or n.tourAnchor
        if n.tourKey~=tourKey or not n.tour or not anchor then
            n.tour={}; for _,item in ipairs(list) do n.tour[#n.tour+1]=item.id end
            n.tourKey=tourKey
        else
            local kept,inTour={},{}
            for _,id in ipairs(n.tour) do
                if present[id] or id==anchor then kept[#kept+1]=id; inTour[id]=true end
            end
            for _,item in ipairs(list) do if not inTour[item.id] then kept[#kept+1]=item.id end end
            n.tour=kept
        end
        local index,at
        for i,id in ipairs(n.tour) do if id==anchor then at=i; break end end
        if at then
            -- Step from the anchor in the tour to the next object still in the list.
            for k=1,#n.tour do
                local id=n.tour[(at-1+dir*k)%#n.tour+1]
                if present[id] then index=id; break end
            end
        end
        if not index then
            for k=1,#n.tour do
                local id=n.tour[dir>0 and k or #n.tour-k+1]
                if present[id] then index=id; break end
            end
        end
        -- The anchor itself is dropped from the tour once it has left the list.
        local tour={}
        for _,id in ipairs(n.tour) do if present[id] then tour[#tour+1]=id end end
        n.tour=tour
        local position=1
        for i,id in ipairs(tour) do if id==index then position=i; break end end
        n.selected=index; n.tourAnchor=index
        describe(present[index],position,#tour,prefix,group or categories[n.category].subs[n.subcategory])
    end
    -- A creature the game itself has targeted (the pad's d-pad cycle), said with the line and
    -- preview the keyboard's period and comma give it, without their place in a list: the game
    -- picked it, nobody stepped through a category, and walking with the left stick the place
    -- was heard over and over as the party came by ("Wyll, 3 of 4", 2026-12-07). One the
    -- scanner does not hold (another of the party sees it) is said the same way from the
    -- creature itself. False when even that fails, so the caller can say it another way.
    -- noCue: no earcon for the way there (the left stick walking, n.padWalking).
    function n.describeEntity(entity,noCue)
        if entity==nil or not n.actor then return false end
        refresh(host.time(),true)
        local key=tostring(entity); local found
        for _,item in ipairs(n.items) do if item.entity~=nil and tostring(item.entity)==key then found=item; break end end
        if not found then
            -- A searched, empty one is out of the list but not out of reach: the pad's target
            -- passing over it says it is empty.
            for _,item in ipairs(n.looted or {}) do
                if item.entity~=nil and tostring(item.entity)==key then describe(item,nil,nil,nil,nil,noCue); return true end
            end
            local item=host.targetItem and host.targetItem(entity)
            if not item then return false end
            diagnose("target-outside-scanner",{id=item.id,name=item.name,kind=item.kind})
            describe(item,nil,nil,nil,nil,noCue); return true
        end
        n.selected=found.id; describe(found,nil,nil,nil,nil,noCue)
        return true
    end
    -- Steps a category or subcategory, passing over the ones with nothing in range. When all
    -- are empty it stays where it was and says so.
    local function switch(field,count,dir)
        refresh(host.time(),true)
        local start=n[field]
        for _=1,count do
            n[field]=(n[field]-1+dir)%count+1
            if field=="category" then n.subcategory=1 end
            rebuild()
            if #n.view>0 or not n.scanAvailable then return true end
        end
        n[field]=start
        if field=="category" then n.subcategory=1 end
        rebuild()
        return false
    end
    -- A searched, empty one counts here too: the setting keeps it out of the lists, not out of
    -- the world, so the cursor on it still says it is empty.
    local function cursorItem()
        local best,gap
        for _,list in ipairs({n.items,n.looted or {}}) do
            for _,item in ipairs(list) do
                local d=distance(n.cursor,item.position)
                local reach=math.min(2.5,item.radius or 0.7)
                if math.abs(n.cursor[2]-item.position[2])<0.8 and d<=reach and (not gap or d<gap) then best,gap=item,d end
            end
        end
        return best
    end
    local function save() host.saveConfig(n.config) end
    local function release()
        host.release(); if host.padRelease then host.padRelease() end
        n.held={}; n.wasMoving=false; n.stepAt=0; n.serial=n.serial+1
    end
    -- A flick-stepped cell aims the game's hover each frame while it holds (a11y-combat-host
    -- aimPoint); whatever ends it gives the hover back to the game.
    local function dropPadAim()
        if n.padOwn and n.padOwn.aim and host.aimPoint then host.aimPoint(nil) end
        n.padOwn=nil
    end
    -- Leaving the pad, everything it was following goes with it, so nothing carries over to its
    -- next use: a stick still counted as steering, a readied action or a press not yet weighed.
    local function forgetPad()
        dropPadAim()
        n.padTargetKey=nil; n.padFrom=nil; n.padWalkedAt=nil; n.padWalking=nil
        n.padSteering=nil; n.padMovedAt=nil; n.padReadied=nil; n.padPressSeen=nil
        n.padAimSteering=nil; n.padAimLogged=nil
    end
    local function recenter()
        n.cursor=copy(n.actor.position); n.gridOrigin=copy(n.cursor); n.lastScan=-math.huge; n.audio.lastHeight=nil
        n.tour=nil; n.tourAnchor=nil
        local room=host.roomAt and host.roomAt(n.cursor); n.roomId=room and room.id
    end
    local function surface(point,maxDelta)
        local p=host.surface(point)
        if not p or math.abs(p[2]-point[2])>(maxDelta or 0.6) then return nil end
        return p
    end
    -- Known walkable ground at or around a point (a door's own tile is a blocker), nearest first.
    local function groundNear(point)
        local p=surface(point,1.5); if p then return p end
        for _,r in ipairs({0.5,1,1.5,2}) do
            for i=0,7 do
                local a=i*math.pi/4
                p=surface({point[1]+math.sin(a)*r,point[2],point[3]+math.cos(a)*r},1.5)
                if p then return p end
            end
        end
    end
    -- The live test's journal (a11y-playtest): each walk, and how it ended.
    local function journal(kind,detail) if host.playtest then host.playtest(kind,detail) end end
    -- When the game finds no route to a far point (live 2026-11-30: a quest lead 160 m off and
    -- 25 m up gave ErrorCause 1 and not one node), go part of the way, as a sighted player
    -- would: to the farthest of 40, 30, 20 or 12 m along the line toward it that the game can
    -- route to. Pressing again goes on from there.
    local HOPS={40,30,20,12}
    -- Passages one walk uses (GO Mods allow four); within PASSAGE_AT m of one it is used where
    -- the character stands; a step of more than PASSAGE_JUMP m between two ticks is the passage
    -- having moved it; PASSAGE_WAIT s without one is a passage that did not; the walk goes on
    -- PASSAGE_SETTLE s after the jump, once the far side has been scanned.
    local MAX_PASSAGES,PASSAGE_AT,PASSAGE_JUMP,PASSAGE_WAIT,PASSAGE_SETTLE=4,2.5,8,15,1.5
    -- A walk to a passage that stopped within this many metres of it has got there.
    local PASSAGE_NEAR=6
    -- A passage not yet in the scan when the walk reaches it is asked again this much later.
    local PASSAGE_RETRY=1.5
    -- The walk's own jumps (autoJump): the game's Jump, at most MAX_JUMPS in one walk; landed
    -- within JUMP_LANDED m of the landing, standing JUMP_STILL s; JUMP_WAIT s without that is a
    -- jump that was not made; the walk goes on JUMP_SETTLE s after, once a scan has run there.
    local JUMP_SPELL="Projectile_Jump"
    local MAX_JUMPS,JUMP_LANDED,JUMP_STILL,JUMP_WAIT,JUMP_SETTLE=4,3,0.5,12,1
    -- A walk in hops goes on hop after hop while each gets it HOP_GAIN m closer, HOP_CHAIN at most.
    local HOP_GAIN,HOP_CHAIN=5,20
    -- Straight toward the goal first, then fanned out HOP_FAN degrees to each side: live
    -- 2026-12-14 north of the windmill the straight line ran into the ravine floor, 11 m down,
    -- and the hop 20 degrees off it reached the very edge of the gap the walk then jumps. A hop
    -- off the line counts only when it ends nearer the goal; HOP_BUDGET s of searches at most.
    local HOP_FAN,HOP_BUDGET={0,-20,20,-40,40},0.6
    local function hopToward(goal)
        local from=n.actor.position
        local dx,dy,dz=goal[1]-from[1],goal[2]-from[2],goal[3]-from[3]
        local flat=math.sqrt(dx*dx+dz*dz)
        if flat<15 then return nil end
        local base,began=math.atan(dx,dz),host.time()
        for _,deg in ipairs(HOP_FAN) do
            local a=base+math.rad(deg)
            for _,step in ipairs(HOPS) do
                if deg~=0 and host.time()-began>HOP_BUDGET then return nil end
                if step<flat-5 then
                    local g=host.surface({from[1]+math.sin(a)*step,from[2]+dy*step/flat,from[3]+math.cos(a)*step})
                    local r=g and host.path(from,g,n.actor.entity,nil,3)
                    if r and r.reached and r.destination then
                        local left=distance(r.destination,goal)
                        if deg==0 or left<flat-HOP_GAIN then return r,left end
                    end
                end
            end
        end
    end
    -- The game's own move order (the click a sighted player gives), to the end of the route or,
    -- when the game refuses a point that far (live 2026-11-30: 236 m into unexplored ground,
    -- "no executable action for target"), to the farthest point of the same route within 120,
    -- 80, 50, 30, 18 or 10 m of walking that it accepts, as a player clicks ahead. A refused
    -- order changes nothing in the game, so the next one is simply tried. Never a placement:
    -- only the game's controller order, only to points of the game's own route.
    -- When the controller refuses even that, the server walks a leg of at most 40 m of the same
    -- route (host.walkMove), routing to it again itself; see a11y-world-server, M.walkMove.
    local LEGS={120,80,50,30,18,10}
    -- A walk whose character has gone DETOUR_FACTOR times its route's length and DETOUR_SLACK m
    -- more without getting there is off on a way of the game's own: live 2026-12-14 the move
    -- order to the edge of a gap, a 24 m route, went round the village for 90 s, and the same
    -- order from 12 m on took 6 s. Then the mod's own route from where it stands is walked in
    -- legs of SHORT_LEG m to its points, each leg asked afresh.
    local DETOUR_FACTOR,DETOUR_SLACK,SHORT_LEG=2,20,15
    local DANGER_CALM=10
    local SERVER_LEG=40
    local function farthest(nodes,from,limit)
        local walked,last,pick=0,from,nil
        for _,p in ipairs(nodes) do
            walked=walked+distance(last,p); last=p
            if walked>limit then break end
            pick=p
        end
        return pick
    end
    local function order(route,ground)
        local ok,reason=host.act(n.actor,ground,nil,true)
        if ok then return true,ground end
        local nodes=route and route.nodes
        if not nodes or #nodes<2 then return false,nil,reason end
        local from=n.actor.position
        if host.walkMove and not n.actor.combat then
            local pick=(route.cost or math.huge)<=SERVER_LEG and ground or farthest(nodes,from,SERVER_LEG)
            if pick and distance(pick,from)>1 and host.walkMove(n.actor,pick) then return true,copy(pick),nil,"server" end
        end
        for _,limit in ipairs(LEGS) do
            if limit<(route.cost or math.huge) then
                local walked,last,pick=0,from,nil
                for _,p in ipairs(nodes) do
                    walked=walked+distance(last,p); last=p
                    if walked>limit then break end
                    pick=p
                end
                if pick and distance(pick,from)>2 and host.act(n.actor,pick,nil,true) then return true,copy(pick),nil,limit end
            end
        end
        return false,nil,reason
    end
    -- guide: Delete (the quest guide) goes toward a target out of sight too, to where it
    -- stands, never through its entity.
    -- Defined after walk (it is used from walk's passage branch and walks on itself).
    local usePassage
    local function walk(target,guide)
        local item=target or cursorItem()
        local what={target=item and item.name or "cursor",objectKind=item and item.kind or nil,quest=item and item.quest or nil,
            guide=guide or nil}
        local fresh=item and item.entity and host.resolve(item.id,n.actor)
        if fresh and (fresh.visible~=true or not fresh.entity) then
            fresh=guide and fresh.position and {position=copy(fresh.position)} or nil
        end
        if guide and not fresh and not item.marker and item.position then fresh={position=copy(item.position)} end
        -- An unexplored opening or a room exit is walked to on the game's own path; the
        -- host checks it is still walkable navigation ground.
        local opening=not fresh and item and item.marker and host.resolve(item.id,n.actor)
        local ground=not fresh and (opening and copy(opening.position) or surface(n.cursor,0.4))
        if not fresh and not ground then
            what.route="blocked"; journal("walk",what)
            speak(T("UnexploredOrBlocked", "Unexplored or blocked")); return
        end
        -- Delete on a marker (unexplored space, an exit, a place) goes onto its very ground, as
        -- Home and Backspace do: within the marker's nearness it stopped a few metres aside (the
        -- player's wish, 2026-12-12). I keeps that nearness, and a person stays approached.
        local exact=guide and opening and not item.questMarker
        if exact then ground=groundNear(ground) or ground end
        -- What the walk goes toward, kept for End (howFar): the target itself, also
        -- while walking to a door or an edge on the way.
        local aim=copy(fresh and fresh.position or ground)
        local near
        if not exact then near=opening and opening.near or guide and fresh and not fresh.entity and (item.near or 3) or nil end
        local route=reach(n.actor.position,fresh and fresh.position or ground,n.actor.entity,fresh and fresh.entity,near)
        local hopLeft
        -- A walk going on from the far side of a passage (watchPassage): how many it has used.
        local passageChain=n.passageChain; n.passageChain=nil; n.passageRetry=nil
        local jumpChain=n.jumpChain; n.jumpChain=nil; n.jumpWatch=nil
        -- A goal on another island of the level (an interior, a cave below) that the game finds
        -- no route to: the first passage of the way there (host.passageOnWay, the game's
        -- navigation portals). The walk goes to its near end; there, with "Go through passages
        -- on the way" on, it uses the passage and goes on toward the same target from the far
        -- side (usePassage, watchPassage), at most MAX_PASSAGES in one walk; off, it stops and
        -- says how to go through. A passage the game does route through needs none of this: the
        -- move order walks through it (host.path).
        if (not route or not route.reached) and host.passageOnWay and not n.actor.combat
            and (passageChain or 0)<MAX_PASSAGES then
            local goal=fresh and fresh.position or ground
            local pass=goal and host.passageOnWay(n.actor.position,goal,n.actor.entity)
            if pass and pass.disabled then
                -- The way on is a passage the game does not let be used plainly: said, and no
                -- walk to it (a hop toward the goal would only circle the wall).
                what.route="passageDisabled"; what.passage=pass.id; journal("walk",what)
                -- The game's own condition, when it is a size: who fits (another party member may).
                local fits=pass.fits=="small" and T("PassageFitsSmall",", only a small character fits through")
                    or pass.fits=="tiny" and T("PassageFitsTiny",", only a tiny creature fits through") or ""
                speak((pass.name and F("PassageClosedNamed","No route; the way on is through %s, which cannot be used plainly",pass.name)
                    or T("PassageClosed","No route; the way on is through a passage that cannot be used plainly"))..fits)
                release(); return
            end
            if pass then
                local onward={id=pass.id,name=pass.name,position=copy(pass.position),count=(passageChain or 0)+1,
                    item=item or {name=what.target,position=copy(goal)},guide=guide or item==nil}
                what.route="passage"; what.passage=pass.id; what.passages=onward.count
                if distance(n.actor.position,pass.position)<=PASSAGE_AT then journal("walk",what); usePassage(onward); release(); return end
                local thing=pass.id and host.resolve(pass.id,n.actor)
                local entity=thing and thing.entity
                local toPass=entity and reach(n.actor.position,pass.position,n.actor.entity,entity)
                if not (toPass and toPass.reached) then toPass=reach(n.actor.position,pass.position,n.actor.entity,nil,1.5) end
                if toPass and toPass.reached and toPass.destination then
                    local ok,stop,reason,leg=order(toPass,toPass.destination)
                    what.metres=toPass.cost and math.floor(toPass.cost+0.5) or nil; what.leg=leg
                    if not ok then what.route="refused" end
                    journal("walk",what)
                    if ok then
                        if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                        n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=toPass.cost,
                            still=host.time(),last=copy(n.actor.position),final=leg and copy(toPass.destination) or nil,legs=leg and 1 or nil,
                            passage=onward}
                        local metres=length(toPass.cost or 0)
                        speak(pass.name and F("MovingToPassageNamed","Moving to %s on the way, %s",pass.name,metres)
                            or F("MovingToPassage","Moving to the passage on the way, %s",metres))
                    else speak(reason or T("MovementUnavailable", "Movement unavailable")) end
                    release(); return
                end
            end
        end
        -- No way but through a door the character cannot open: go to that door, as a sighted
        -- player walks up to the gate in the way; opening it is theirs (M, then I).
        if (not route or not route.reached) and host.doorOnWay and not n.actor.combat then
            local door=host.doorOnWay(n.actor.position,fresh and fresh.position or ground,n.actor.entity,fresh and fresh.entity,near)
            local toDoor=door and reach(n.actor.position,door.position,n.actor.entity,door.entity)
            -- A door the game will not approach as an object is gone up to as ground.
            if door and not (toDoor and toDoor.reached) then toDoor=reach(n.actor.position,door.position,n.actor.entity,nil,1.5) end
            if toDoor and toDoor.reached and toDoor.destination then
                local ok,stop,reason,leg=order(toDoor,toDoor.destination)
                what.route=ok and "door" or "refused"; what.door=door.id; what.metres=toDoor.cost and math.floor(toDoor.cost+0.5) or nil
                what.leg=leg; journal("walk",what)
                if ok then
                    if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                    n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=toDoor.cost,
                        still=host.time(),last=copy(n.actor.position),final=leg and copy(toDoor.destination) or nil,legs=leg and 1 or nil,
                        door=true}
                    speak(F("MovingToDoor","Moving to the shut door on the way, %s",length(toDoor.cost or door.along)))
                else speak(reason or T("MovementUnavailable", "Movement unavailable")) end
                release(); return
            end
        end
        -- No way but a jump across a gap (host.jumpToward, GO Mods' idea): walk to the edge, and
        -- there the landing goes under the cursor. With "Jump across gaps on the way" on, the walk
        -- jumps itself with the game's own Jump, readied from its bar and used at the landing
        -- only when the game's preview there says it can be (combat.useAtPoint), then goes on
        -- toward the same target from the landing (watchJump), at most MAX_JUMPS in one walk.
        -- Off, or when the game will not: the jump is the player's (Ctrl+Z, Enter).
        if (not route or not route.reached) and host.jumpToward and not n.actor.combat and (jumpChain or 0)<MAX_JUMPS then
            local goal=fresh and fresh.position or ground
            local jump=goal and host.jumpToward(n.actor.position,goal,n.actor.entity,near)
            if jump then
                what.route="jump"; what.gap=jump.gap; what.jumps=(jumpChain or 0)+1
                local onward={item=item or {name=what.target,position=copy(goal)},guide=guide or item==nil,count=(jumpChain or 0)+1}
                local function atEdge()
                    n.cursor=copy(jump.landing); n.audio.lastHeight=nil; n.lastScan=-math.huge
                    local ahead=length(distance(n.actor.position,jump.landing))
                    local function yours(why)
                        n.jumpWatch=nil
                        local hint=F("JumpAtEdge","At the edge; the landing is under the cursor, %s ahead. Ctrl+Z readies the jump, Enter jumps",ahead)
                        why=type(why)=="string" and why:gsub("[%s%.!]+$","") or ""
                        speak(why~="" and F("JumpRefused","The jump is not made: %s. %s",why,hint) or hint)
                    end
                    if not (n.config.autoJump and combat and combat.useAtPoint) or n.actor.combat then yours(); return end
                    local started,why=combat.useAtPoint(JUMP_SPELL,copy(jump.landing),function(ok,reason)
                        if not ok then journal("arrive",{target=onward.item.name,result="jumpRefused",why=reason}); yours(reason); return end
                        if n.jumpWatch then n.jumpWatch.clicked=host.time() end
                    end)
                    if not started then journal("arrive",{target=onward.item.name,result="jumpNotReadied",why=why}); yours(); return end
                    n.jumpWatch={landing=copy(jump.landing),from=copy(n.actor.position),at=host.time(),item=onward.item,guide=onward.guide,count=onward.count}
                    journal("jump",{target=onward.item.name,gap=jump.gap,count=onward.count})
                    speak(F("JumpingAcross","Jumping across, %s",ahead))
                end
                if distance(n.actor.position,jump.takeoff)<=1.5 then journal("walk",what); atEdge(); release(); return end
                local walkRoute=jump.walk
                local ok,stop,reason,leg=order(walkRoute,walkRoute.destination or jump.takeoff)
                what.metres=walkRoute.cost and math.floor(walkRoute.cost+0.5) or nil; what.leg=leg
                if not ok then what.route="refused" end
                journal("walk",what)
                if ok then
                    if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
                    n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=walkRoute.cost,
                        still=host.time(),last=copy(n.actor.position),final=leg and copy(walkRoute.destination or jump.takeoff) or nil,
                        legs=leg and 1 or nil,jump=atEdge}
                    speak(F("JumpOnWay","The way needs a jump of %s; walking to the edge, %s",length(jump.gap),length(walkRoute.cost or 0)))
                else speak(reason or T("MovementUnavailable", "Movement unavailable")) end
                release(); return
            end
        end
        -- A walk going on from the end of a hop (watchWalk): how far was left before it.
        local chain=n.hopChain; n.hopChain=nil
        if not route or not route.reached then
            local goal=fresh and fresh.position or ground
            local hop,left=hopToward(goal)
            -- A hop that gets no closer ends the walk: round and round a wall is no way.
            if hop and chain and left>chain.left-HOP_GAIN then hop=nil end
            if not hop then
                what.route="noRoute"; what.hops=chain and chain.count or nil; journal("walk",what)
                speak((guide or target~=nil) and T("GuideNoRoute", "No route toward the target") or T("NoPathToCursor", "No path to cursor")); return
            end
            route,hopLeft=hop,left
            ground=hop.destination
        end
        if (fresh or near) and not hopLeft then ground=route.destination end
        if not ground then what.route="noRoute"; journal("walk",what); speak(T("NoPathToCursor", "No path to cursor")); return end
        -- In a fight the move is the game's own click on the ground (host.combatMove): the
        -- controller order is refused there. The ground is the end of the game's own route.
        local ok,reason,stop,leg
        if n.actor.combat and host.combatMove then ok=host.combatMove(n.actor,ground); stop=ground
        else ok,stop,reason,leg=order(route,ground) end
        what.route=ok and (hopLeft and "hop" or "reached") or "refused"; what.metres=route.cost and math.floor(route.cost+0.5) or nil
        what.left=hopLeft and math.floor(hopLeft+0.5) or nil; what.leg=leg
        -- A hazard the game's route crosses (fire, acid, a poison cloud on explored ground) is
        -- said with the start, as a sighted player sees the path run through it.
        local hazard=ok and host.hazardOnRoute and host.hazardOnRoute(route.nodes,n.actor.position)
        local onWay=hazardPart(hazard)..(ok and passagePart(route) or "")
        if hazard then what.hazard=hazard.name; what.hazardEnds=hazard.ends end
        journal("walk",what)
        -- Watched in tick until the party gets there, stops short, or a minute and a half passes.
        -- A walk in legs goes on from each leg's end to the end of the route (watchWalk).
        if ok then
            if n.walkWatch then journal("arrive",{target=n.walkWatch.target,quest=n.walkWatch.quest,result="replaced"}) end
            n.walkWatch={target=what.target,quest=what.quest,goal=aim,goalNear=near,named=item~=nil,position=copy(stop),started=host.time(),expect=route.cost,
                still=host.time(),last=copy(n.actor.position),final=leg and copy(ground) or nil,legs=leg and 1 or nil,guide=guide,
                underFire=n.lastDanger~=nil and host.time()-n.lastDanger<DANGER_CALM or nil}
            -- Part of the way: at its end the walk is asked again from there, toward the same
            -- target (live 2026-12-12: one hop of 30 m, then silence with 267 m to go).
            -- Getting to a place's point counts it as stood in (host.placeVisited).
            if item and item.placeRow and not item.entrance and not hopLeft then n.walkWatch.place=item.id end
            -- An unexplored place's entrance row (another island): the passage there is used on
            -- arrival as any other on the way, and the walk goes on to the place.
            if item and item.entrance and item.passage and not hopLeft and (passageChain or 0)<MAX_PASSAGES then
                n.walkWatch.passage={id=item.passage,name=host.passageName and host.passageName(item.passage),
                    position=copy(item.position),count=(passageChain or 0)+1,item=item,guide=guide}
            end
            if hopLeft and (chain and chain.count or 0)<HOP_CHAIN then
                -- The walk's own goal (aim), not the hop's end: a walk to the cursor took the hop's
                -- end for its goal, "arrived" there and stood (live 2026-12-14, 88 m short).
                n.walkWatch.hop={item=item or {name=what.target,position=copy(aim)},
                    guide=guide or item==nil,left=hopLeft,count=(chain and chain.count or 0)+1}
            end
        end
        if ok and hopLeft then speak(F("MovingToward", "Moving toward it; %s left after this", length(hopLeft))..onWay)
        elseif ok and route.approach then
            speak(F("MovingNearTarget", "Moving to the nearest reachable spot, %s from the target",
                length(distance(ground,fresh and fresh.position or ground)))..onWay)
        else speak(ok and (T("Moving", "Moving")..onWay) or (reason or T("MovementUnavailable", "Movement unavailable"))) end
        release()
    end
    -- At a passage on the way (walk above): with the setting on, the game's own use of it, as
    -- I on it (host.actChecked: the game's reason when it will not), then watchPassage waits
    -- for the party to come out on the far side and walks on toward the same target. Off, or
    -- when the passage cannot be found in the world: where it is and how to go through.
    local function lockedText(p)
        return p.name and F("PassageLockedNamed","At %s on the way; it is locked: a key or picking the lock opens it, I acts on it",p.name)
            or T("PassageLocked","At the passage on the way; it is locked: a key or picking the lock opens it, I acts on it")
    end
    function usePassage(p)
        -- Locked: the opening is the player's (a key, picking the lock, I on it), as at a shut door.
        if host.passageLocked and host.passageLocked(p.id) then speak(lockedText(p)); return end
        local thing=p.id and host.resolve(p.id,n.actor)
        -- Right after a reload or an arrival the scan may not have the passage yet, nor its lock
        -- (live 2026-12-13: at the first tick the doors beside Tav were not resolved, a few
        -- seconds later resolved and locked): asked again once, PASSAGE_RETRY s later.
        if n.config.usePassages and not (thing and thing.entity) and not p.retried then
            p.retried=true; n.passageRetry={passage=p,due=host.time()+PASSAGE_RETRY}; return
        end
        if not n.config.usePassages or not (thing and thing.entity) then
            speak(p.name and F("AtPassageNamed","At %s on the way; V lists it, I goes through",p.name)
                or T("AtPassage","At the passage on the way; V lists it, I goes through"))
            return
        end
        local function said(ok,reason)
            if not ok then n.passageWatch=nil; speak(reason or T("InteractionUnavailable", "Interaction unavailable")); return end
            speak(p.name and F("GoingThroughPassageNamed","Going through %s",p.name) or T("GoingThroughPassage","Going through the passage"))
        end
        local now=host.time()
        n.passageWatch={from=copy(n.actor.position),last=copy(n.actor.position),at=now,item=p.item,guide=p.guide,count=p.count,passage=p}
        journal("passage",{target=p.item and p.item.name,passage=p.id,count=p.count})
        if host.actChecked then host.actChecked(n.actor,thing.position,thing.entity,said)
        else said(host.act(n.actor,thing.position,thing.entity,false)) end
    end
    -- The party came out on the far side when the character's position jumps (a passage moves
    -- it at once, often hundreds of metres in the level's coordinates). Then, once a scan has
    -- run there, the same walk again toward the same target, found afresh in the list (an
    -- unexplored place's row moves from its entrance to the place). No jump within
    -- PASSAGE_WAIT seconds: the passage did not take the party.
    local function watchPassage(now)
        local retry=n.passageRetry
        if retry and now>=retry.due then n.passageRetry=nil; if n.actor and not n.actor.combat then usePassage(retry.passage) end end
        local pw=n.passageWatch
        if not pw or not n.actor then return end
        if n.actor.combat then n.passageWatch=nil; return end
        local here=n.actor.position
        if not pw.jumped then
            if distance(here,pw.last)>PASSAGE_JUMP then pw.jumped=now; n.lastScan=-math.huge
            elseif now-pw.at>PASSAGE_WAIT then
                n.passageWatch=nil
                journal("arrive",{target=pw.item and pw.item.name,result="passageNotTaken"})
                -- Its state may have come since (a lock found on trying it).
                speak(host.passageLocked and pw.passage and host.passageLocked(pw.passage.id) and lockedText(pw.passage)
                    or T("PassageNotTaken","The passage did not take the party"))
                return
            end
            pw.last=copy(here)
            return
        end
        if now-pw.jumped<PASSAGE_SETTLE or not (n.lastScan>pw.jumped) then return end
        n.passageWatch=nil
        local item=pw.item
        if item and item.id then
            for _,it in ipairs(n.items) do if it.id==item.id then item=it; break end end
        end
        journal("arrive",{target=item and item.name,result="passageCrossed",passages=pw.count})
        n.passageChain=pw.count
        walk(item,pw.guide)
        n.passageChain=nil
    end
    -- The walk's own jump (atEdge in walk): landed once the character stands within JUMP_LANDED
    -- m of the landing for JUMP_STILL s; then, once a scan has run there, the same walk again
    -- toward the same target. No landing within JUMP_WAIT s: the jump was not made, and the
    -- landing stays under the cursor for the player's own.
    local function watchJump(now)
        local jw=n.jumpWatch
        if not jw or not n.actor then return end
        if n.actor.combat then n.jumpWatch=nil; return end
        local here=n.actor.position
        if not jw.landed then
            local near=distance(here,jw.landing)<=JUMP_LANDED
            if near and jw.last and distance(here,jw.last)<0.2 then
                jw.stillSince=jw.stillSince or now
                if now-jw.stillSince>=JUMP_STILL then jw.landed=now; n.lastScan=-math.huge end
            else jw.stillSince=nil end
            jw.last=copy(here)
            if not jw.landed and now-jw.at>JUMP_WAIT then
                n.jumpWatch=nil
                journal("arrive",{target=jw.item and jw.item.name,result="jumpNotMade"})
                speak(T("JumpNotMade","The jump was not made; the landing is under the cursor. Ctrl+Z readies the jump, Enter jumps"))
            end
            return
        end
        if now-jw.landed<JUMP_SETTLE or not (n.lastScan>jw.landed) then return end
        n.jumpWatch=nil
        local item=jw.item
        if item and item.id then
            for _,it in ipairs(n.items) do if it.id==item.id then item=it; break end end
        end
        journal("arrive",{target=item and item.name,result="jumped",jumps=jw.count})
        n.jumpChain=jw.count
        walk(item,jw.guide)
        n.jumpChain=nil
    end
    -- How a watched walk ended: within 2 m of where it was going (arrived), standing still for
    -- 4 s anywhere else (stopped), or 90 s without either (timeout).
    local function watchWalk(now)
        local w=n.walkWatch
        if not w or not n.actor then return end
        local here=n.actor.position
        local left=distance(here,w.position)
        local result
        -- How far the character has gone since the walk began, against the route's length.
        if w.expect then
            w.walked=(w.walked or 0)+(w.prev and distance(here,w.prev) or 0); w.prev=copy(here)
            if w.walked>w.expect*DETOUR_FACTOR+DETOUR_SLACK and left>2 and not n.actor.combat then
                local target=w.final or w.position
                local route=reach(here,target,n.actor.entity,nil,1)
                local pick=route and route.reached and route.nodes and farthest(route.nodes,here,SHORT_LEG)
                journal("detour",{target=w.target,walked=math.floor(w.walked+0.5),expected=math.floor(w.expect+0.5),
                    left=math.floor(distance(here,target)+0.5),rerouted=pick~=nil})
                w.expect=nil
                if pick and distance(pick,here)>1 and host.act(n.actor,pick,nil,true) then
                    w.final=copy(target); w.short=true; w.legs=(w.legs or 0)+1
                    w.position=copy(pick); w.started=now; w.still=now; w.last=copy(here)
                    return
                end
            end
        end
        if left<=2 then result="arrived"
        else
            if distance(here,w.last)>0.2 then w.still=now; w.last=copy(here)
            elseif now-w.still>=4 then result="stopped" end
            if not result and now-w.started>=90 then result="timeout" end
        end
        -- The next leg: a fresh route from here to the end, ordered the same way. Not in a fight
        -- (the fight's own moves take over) and not past 60 legs.
        if result=="arrived" and w.final and distance(here,w.final)>2.5 then
            local route=not n.actor.combat and w.legs<60 and reach(here,w.final,n.actor.entity,nil,1)
            local ok,stop,_,leg
            -- After a detour, legs to the points of the mod's own route.
            local pick=w.short and route and route.reached and route.nodes and farthest(route.nodes,here,SHORT_LEG)
            if pick and distance(pick,w.final)>2.5 and distance(pick,here)>1 then
                if host.act(n.actor,pick,nil,true) then ok,stop,leg=true,copy(pick),"short" end
            elseif route and route.reached then ok,stop,_,leg=order(route,route.destination or w.final) end
            if ok then
                w.legs=w.legs+1; w.position=copy(stop); w.started=now; w.still=now; w.last=copy(here)
                journal("leg",{target=w.target,quest=w.quest,leg=leg,legs=w.legs,left=math.floor(distance(here,w.final)+0.5)})
                return
            end
            result=n.actor.combat and "combat" or "legRefused"; left=distance(here,w.final)
            if not n.actor.combat then speak(T("GuideNoRoute", "No route toward the target")) end
        elseif result=="stopped" and w.hop and not n.actor.combat then
            -- A hop that stood still on the way (live 2026-12-14: 26 m short of a 54 m hop's end,
            -- and silence): the same walk again from here, which must end nearer the goal than
            -- the character stands now, as any next hop must.
            n.walkWatch=nil
            local goal=w.hop.item and w.hop.item.position
            journal("arrive",{target=w.target,quest=w.quest,result="hopStalled",left=math.floor(left+0.5),legs=w.legs,hops=w.hop.count})
            n.hopChain={left=goal and distance(here,goal) or w.hop.left,count=w.hop.count}
            walk(w.hop.item,w.hop.guide)
            n.hopChain=nil
            return
        elseif result=="arrived" and w.hop and not n.actor.combat then
            -- The end of a hop: the same walk again from here (a route now, a door, a jump or
            -- the next hop), which says what it does.
            n.walkWatch=nil
            journal("arrive",{target=w.target,quest=w.quest,result="hop",left=math.floor(left+0.5),legs=w.legs,hops=w.hop.count})
            n.hopChain={left=w.hop.left,count=w.hop.count}
            walk(w.hop.item,w.hop.guide)
            n.hopChain=nil
            return
        elseif w.passage and result and result~="timeout" then
            -- The game's approach to the passage item stops a few metres from it (live
            -- 2026-12-13: 3.9 m from the crevice's portal end, and the walk ended silently), so
            -- anywhere within PASSAGE_NEAR is there: its use walks the rest itself.
            n.walkWatch=nil
            journal("arrive",{target=w.target,quest=w.quest,result="passage",legs=w.legs,left=math.floor(distance(here,w.passage.position)+0.5)})
            if distance(here,w.passage.position)<=PASSAGE_NEAR then usePassage(w.passage)
            else speak(T("GuideNoRoute", "No route toward the target")) end
            return
        elseif result=="arrived" and w.jump then w.jump()
        elseif result=="arrived" and w.door then speak(T("AtShutDoor", "At the shut door; M selects it, I acts on it"))
        elseif result=="arrived" and w.guide then speak(T("GuideArrived", "Arrived; the target is near")) end
        if result then
            n.walkWatch=nil
            if result=="arrived" and w.place and host.placeVisited then host.placeVisited(w.place); n.lastScan=-math.huge end
            journal("arrive",{target=w.target,quest=w.quest,result=result,left=math.floor(left+0.5),legs=w.legs})
        end
    end
    -- Harm or a check out of a fight (a11y-combat): a walk the mod started in calm stops where
    -- the character stands, as a sighted player stops on seeing flames or a warning. A walk
    -- started within DANGER_CALM seconds of harm is the player getting away and goes on.
    function n.danger(now)
        now=now or host.time()
        local w=n.walkWatch
        n.lastDanger=now
        if not w or w.underFire or not n.actor or n.actor.combat then return false end
        n.walkWatch=nil
        journal("arrive",{target=w.target,quest=w.quest,result="danger",legs=w.legs})
        if host.walkStop then host.walkStop(n.actor) end
        host.act(n.actor,copy(n.actor.position),nil,true)
        return true
    end
    -- The scanner's place for what a log line begins with (the attacker in "X shoots Y"):
    -- the longest name of a listed thing that the line starts with, nearest to the character.
    function n.whereIs(line)
        if type(line)~="string" or not n.actor then return nil end
        local best
        for _,item in ipairs(n.items) do
            local name=item.name
            if type(name)=="string" and #name>1 and item.position and line:sub(1,#name)==name then
                local d=distance(item.position,n.actor.position)
                if not best or #name>#best.name or #name==#best.name and d<best.d then best={name=name,d=d,item=item} end
            end
        end
        return best and (best.name..", "..spatial(best.item.position,n.actor.position)) or nil
    end
    -- Shift+Delete: stop a walk. The game's own move order to where the character stands now,
    -- as a player clicks at their feet; a walk in legs goes no further.
    local function stopWalk()
        local w=n.walkWatch; n.walkWatch=nil
        if w then journal("arrive",{target=w.target,quest=w.quest,result="stoppedByPlayer",legs=w.legs}) end
        if not n.actor or n.actor.combat then speak(T("MovementUnavailable", "Movement unavailable")); return end
        -- A server leg stops on the server; a controller walk by an order at the character's feet.
        local server=host.walkStop and host.walkStop(n.actor)
        local ok=host.act(n.actor,copy(n.actor.position),nil,true)
        speak((ok or server) and T("WalkStopped", "Stopped") or T("MovementUnavailable", "Movement unavailable"))
        release()
    end
    -- Delete: the guide. The selected quest's target (or the selected object), walked to on
    -- the game's route: to it, to the walkable ground nearest it, or part of the way.
    local function guideWalk()
        local item=selected()
        if not item then speak(T("NothingSelected", "Nothing selected")); return end
        if item.questRow then
            local row=item
            item=activeTarget(item)
            if not item then speak(noTargetText(row)); return end
        end
        if item.travel then speak(T("QuestFastTravelHow", "Open the map with Ctrl+M and travel to this waypoint")); return end
        return walk(item,true)
    end
    -- End: how far is left (the player's wish, 2026-12-13: while walking on, nothing
    -- said whether the target came closer, and the scanner measures from the cursor, which
    -- stays where it was). During a walk its target, else the selected object: the game's
    -- route from the character now, then the direction and straight distance from it.
    local function howFar()
        if not n.actor then speak(T("MovementUnavailable", "Movement unavailable")); return end
        local w=n.walkWatch
        local name,point,near
        if w and w.goal then
            name,point,near=w.named and w.target or nil,w.goal,w.goalNear
        else
            local item=activeTarget(selected())
            if not item or not item.position then speak(T("NothingSelected", "Nothing selected")); return end
            name,point,near=item.name,item.position,item.near
        end
        local route=routeText({position=point,near=near}):gsub("^, ","")
        local text=route..", "..spatial(point,n.actor.position)
        speak(name and (name..", "..text) or text)
    end
    local function interact(item)
        if not item then speak(T("NothingUnderTheCursor", "Nothing under the cursor")); return end
        -- A quest row is acted on through the target it stands for: going there.
        if item.questRow then
            local row=item
            item=activeTarget(item)
            if not item then speak(noTargetText(row)); return end
        end
        -- A shrine on another level is reached by the map's fast travel, not by walking.
        if item.travel then speak(T("QuestFastTravelHow", "Open the map with Ctrl+M and travel to this waypoint")); return end
        -- There is nothing to use at an opening or a room exit; acting on it means going there.
        if item.marker then return walk(item) end
        -- Resolve the entity, visibility and position again immediately before acting.
        local fresh=host.resolve(item.id,n.actor)
        if not fresh or fresh.visible~=true then speak(T("TargetNoLongerAvailable", "Target no longer available")); return end
        local function said(ok,reason)
            speak(ok and (fresh.entity and F("InteractingWithTarget", "Interacting with %s", fresh.name) or T("ActionAtCursor", "Action at cursor")) or (reason or T("InteractionUnavailable", "Interaction unavailable")))
        end
        -- An object is asked of the game first and followed after (host.actChecked): its reason
        -- when it will not, or when nothing came of it.
        if fresh.entity and host.actChecked then host.actChecked(n.actor,fresh.position,fresh.entity,said)
        else said(host.act(n.actor,fresh.position,fresh.entity,false)) end
        release()
    end
    local rows={
        {key="primary",label="Primary cursor mode",values={"continuous","steps"}},
        {key="speed",label="Cursor speed",delta=0.3048,min=0.5,max=15},
        {key="step",label="Cursor step size",delta=0.3048,min=0.15,max=5},
        {key="units",label="Distance units",values={"metres","feet"}},
        {key="wallSlide",label="Slide along walls",boolean=true},
        {key="northUp",label="Keep the camera facing north",boolean=true},
        -- "changes": a11y-world-radar sounds a direction only when its way opens or closes.
        {key="walls",label="Wall tones",values={"off","moving","changes","continuous"}},
        {key="sonar",label="Sonar",values={"off","moving","continuous"}},
        -- The height tone (a beep per high-ground height); its id is the old slope tone's, kept
        -- for saved settings.
        {key="slope",label="Height tone",boolean=true},
        {key="hazardCues",label="Hazard sounds under the cursor",boolean=true},
        {key="footsteps",label="Footsteps under the cursor",boolean=true},
        {key="footstepVolume",label="Footstep volume",values={"veryQuiet","quiet","medium"}},
        {key="volume",label="Navigation audio volume",delta=0.1,min=0,max=1},
        {key="sonarRange",label="Sonar range",delta=1,min=2,max=50},
        {key="wallRange",label="Wall tone range",delta=0.3048,min=1,max=12},
        {key="range",label="Scanner range",delta=5,min=5,max=100},
        {key="padChords",label="Pad chords",boolean=true},
        {key="padLayout",label="Pad layout",values={"dpad","chords"}},
        {key="hideLooted",label="Hide searched empty containers and bodies",boolean=true},
        {key="hideFurnishings",label="Furniture and tableware only in their own subcategory",boolean=true},
        {key="questHelp",label="Quest helper",values=QUEST_HELP},
        {key="hideTargetless",label="Hide quests without a target",boolean=true},
        -- Off by default: a place's name can tell what waits there (the no-spoilers rule).
        {key="placeNames",label="Names of unexplored places",boolean=true},
        -- On by default (the player's choice, 2026-12-13): a walk of the mod (Backspace,
        -- Delete, the quest guide, an unexplored place) whose way runs through a passage the
        -- game does not route through uses it at the near end and goes on from the far side.
        -- Off, the walk stops there, as it did before.
        {key="usePassages",label="Go through passages on the way",boolean=true},
        {key="autoJump",label="Jump across gaps on the way",boolean=true},
        {key="rememberSeen",label="Remember seen objects",boolean=true},
        {key="sayLit",label="Say which lights are lit",boolean=true},
        {key="marks",label="Own marks",boolean=true},
    }
    -- The mod settings: one model for both ways in, Ctrl+Shift+M here and the BG3Access tab the
    -- graph adds to the game's Options (a11y-graph-host, through n.settings). Three pages: the
    -- navigation settings, the keys, and the audio glossary, each sound the layer plays with what
    -- it means (a11y-world-audio GLOSSARY). The keys page names the device in use, as the key list
    -- does (Ctrl+F1 the keyboard's, both triggers the pad's): the world keys, each to rebind, on
    -- the keyboard; every pad chord, read only, while the game is in its pad mode, so a pad player
    -- hears the pad's without the keyboard's list (issue #50, 2026-12-15). The device is asked
    -- once, as the page opens (settings.open): the pad's page ("padKeys") and the keyboard's have
    -- rows of their own, and a page that changed its rows under the cursor when the game switched
    -- device left the menu's index on a row that was gone (review of #51, 2026-12-18).
    local PAGES={{page="navigation",label="Navigation"},{page="keys",label="Key bindings"},{page="glossary",label="Audio glossary"}}
    local padRows -- the pad's chords as rows, set once the key list's helpers below exist
    local function padMode() return host.padMode ~= nil and host.padMode() end
    local settings={}
    n.settings=settings
    function settings.pages() return PAGES end
    -- The page a page row opens: the keys page is the pad's while the game is in its pad mode.
    function settings.open(row)
        if row.page=="keys" and padMode() then return "padKeys" end
        return row.page
    end
    -- An open page's name, as its row says it.
    function settings.title(page)
        if page=="padKeys" then return T("ModSettingsPagepadKeys","Controller bindings") end
        for _,row in ipairs(PAGES) do if row.page==page then return T("ModSettingsPage"..page,row.label) end end
    end
    function settings.rows(page)
        local out={}
        if page=="navigation" then
            for _,row in ipairs(rows) do out[#out+1]=row end
            out[#out+1]={reset=true,label="Restore navigation defaults"}
        elseif page=="padKeys" then
            for _,row in ipairs(padRows()) do out[#out+1]=row end
        elseif page=="keys" then
            for _,binding in ipairs(n.bindings) do out[#out+1]={binding=binding,label=binding.label} end
            out[#out+1]={resetKeys=true,label="Restore default keys"}
        elseif page=="glossary" then
            for _,entry in ipairs(audio.GLOSSARY or {}) do out[#out+1]={sample=entry,label=entry.label} end
        end
        return out
    end
    -- A row's stable name, for the graph's entry keys.
    function settings.id(row)
        return row.page or row.key or row.binding and row.binding.id or row.sample and row.sample.id
            or row.padKey or row.resetKeys and "resetKeys" or "reset"
    end
    function settings.label(row)
        if row.page then return settings.title(settings.open(row)) end
        if row.binding then return T("WorldBinding"..row.binding.id,row.label) end
        if row.sample then return T("Glossary"..row.sample.id,row.label) end
        if row.padKey then return row.label end
        if row.resetKeys then return T("WorldSettingresetKeys",row.label) end
        return T("WorldSetting"..(row.key or "reset"),row.label)
    end
    function settings.value(row)
        if row.binding then
            local labels={}; for _,chord in ipairs(row.binding.chords) do labels[#labels+1]=keys.label(chord) end
            return table.concat(labels,", ")
        elseif row.padKey then return row.value or ""
        elseif row.key then
            local v=n.config[row.key]
            return type(v)=="boolean" and (v and T("On", "on") or T("Off", "off"))
                or type(v)=="number" and string.format("%.2f",v) or E(v)
        end
        return ""
    end
    -- Left and Right on a setting (dir -1 or 1); an on/off one flips either way.
    function settings.change(row,dir)
        if not row.key then return false end
        if row.boolean then n.config[row.key]=not n.config[row.key]
        elseif row.values then
            local index=1; for i,v in ipairs(row.values) do if v==n.config[row.key] then index=i; break end end
            n.config[row.key]=row.values[(index-1+dir)%#row.values+1]
        else n.config[row.key]=math.max(row.min,math.min(row.max,n.config[row.key]+dir*row.delta)) end
        if row.key=="primary" then n.overlay=n.config.primary end
        save(); return true
    end
    -- Each page restores its own: the settings leave the keys alone, the keys the settings.
    function settings.reset(row)
        if row.reset then
            for k,v in pairs(defaults) do if k~="bindings" then n.config[k]=v end end
            n.overlay=n.config.primary
        elseif row.resetKeys then n.config.bindings={}; n.bindings,n.keymap=assert(keys.build())
        else return false end
        save(); return true
    end
    -- What a binding waiting for its new key captures: every key with every modifier.
    function settings.captureChords()
        local chords={}
        for mods=0,7 do for key=4,103 do chords[#chords+1]=key+mods*512 end end
        return chords
    end
    local captureChords=settings.captureChords()
    -- A key pressed while a binding waits for its new one: "cancelled" (Escape), "conflict"
    -- (refused, still waiting), "bound", or nil for a modifier alone (still waiting).
    function settings.capture(id,chord)
        local key=chord%512
        if key==keys.scan.ESCAPE then return "cancelled" end
        if key>=224 then return nil end
        local override={}; for k,v in pairs(n.config.bindings) do override[k]=v end
        override[id]={chord}
        local bindings,map=keys.build(override)
        if not bindings then return "conflict" end
        n.config.bindings=override; n.bindings,n.keymap=bindings,map
        save(); return "bound"
    end
    -- The graph's capture, where the world holds no keys of its own (the Options): the next
    -- chord goes to done(result) with capture's answer, through the world's own input
    -- (settingsTick). A conflict leaves it waiting, as the menu's own capture does.
    function settings.listen(id,done)
        n.listening={id=id,done=done,context="settings/capture/"..id}
        host.release()
    end
    function settings.listening() return n.listening~=nil end
    function settings.cancel() n.listening=nil; host.release() end
    -- Enter on a glossary entry: its sounds after SAMPLE_WAIT, so the word said on the way to it
    -- and the press itself are over, and the sound is heard alone (the player's wish, 2026-12-13).
    function settings.play(entry) n.sample={entry=entry,at=host.time()+SAMPLE_WAIT} end
    -- The menu walks other lists too (Shift+U's): opened with rows of its own, read(row) says
    -- one, enter(row) is Enter on it, escape() may take Escape first (a step back) and closed
    -- is what closing it says. Opened without them it is the mod settings: the pages, and a
    -- page's rows once one is open (n.menu.page).
    local function menuRows()
        if n.menu and n.menu.rows then return n.menu.rows end
        if n.menu and n.menu.page then return settings.rows(n.menu.page) end
        return PAGES
    end
    local function menuSpeak()
        local list=menuRows(); local row=list[n.menu.index]
        if not row then return end
        if n.menu.read then speak(n.menu.read(row)..", "..F("PositionOf", "%s of %s", n.menu.index, #list)); return end
        local value=settings.value(row)
        speak(settings.label(row)..(value~="" and ", "..value or "")..", "..F("PositionOf", "%s of %s", n.menu.index, #list))
    end
    local function menuKey(chord,repeated)
        local key=chord%512; local list=menuRows(); local row=list[n.menu.index]
        if n.menu.capture then
            if repeated then return end
            local result=settings.capture(n.menu.capture,chord)
            if not result then return end
            if result=="conflict" then speak(T("ConflictingOrInvalidKeyBinding", "Conflicting or invalid key binding")); return end
            n.menu.capture=nil; release(); menuSpeak(); return
        end
        local enter=(key==keys.scan.RETURN or key==keys.scan.KP_ENTER) and not repeated
        if key==keys.scan.ESCAPE then
            if n.menu.escape and n.menu.escape() then return end
            if n.menu.page then
                n.menu.page,n.menu.index,n.menu.back=nil,n.menu.back or 1,nil; menuSpeak(); return
            end
            local closed=n.menu.closed
            n.menu=nil; release(); speak(closed or T("ModSettingsClosed", "Mod settings closed")); return
        end
        if repeated and (key==keys.scan.RETURN or key==keys.scan.KP_ENTER or key==keys.scan.SPACE) then return end
        if key==keys.scan.UP or key==keys.scan.DOWN then
            n.menu.index=(n.menu.index-1+(key==keys.scan.UP and -1 or 1))%#list+1; menuSpeak()
        elseif key==keys.scan.HOME or key==keys.scan.END then
            n.menu.index=key==keys.scan.HOME and 1 or #list; menuSpeak()
        elseif n.menu.rows then
            if enter and n.menu.enter then n.menu.enter(row) end
        elseif key==keys.scan.SPACE then
            speak(row.page and T("PressEnterToOpen", "Press Enter to open. Escape goes back.")
                or row.sample and T("PressEnterToHearTheSound", "Press Enter to hear the sound. Escape goes back.")
                or row.binding and T("PressEnterThenTheNewKeyOrChordEscapeCancels", "Press Enter, then the new key or chord. Escape cancels.")
                or row.padKey and T("PadBindingHelp", "The pad's buttons for this; they cannot be changed yet.")
                or T("UseLeftAndRightToChangeThisSettingEscapeClosesSettings", "Use Left and Right to change this setting. Escape closes settings."))
        elseif enter and row.page then
            n.menu.back,n.menu.page,n.menu.index=n.menu.index,settings.open(row),1; menuSpeak()
        elseif enter and row.sample then settings.play(row.sample)
        elseif enter and row.binding then
            n.menu.capture=row.binding.id; release(); speak(T("PressTheNewKeyOrChordEscapeCancels", "Press the new key or chord. Escape cancels."))
        elseif enter and (row.reset or row.resetKeys) then
            settings.reset(row); release(); menuSpeak()
        elseif row.key and (key==keys.scan.LEFT or key==keys.scan.RIGHT or key==keys.scan.RETURN and row.boolean) then
            settings.change(row,key==keys.scan.LEFT and -1 or 1); menuSpeak()
        end
    end
    -- U and Shift+U: who is around, as groups (a11y-world-field), in a fight or out of one. The
    -- people are the scanner's, so U and Period speak of the same creatures under the same rules
    -- of sight; the ones seen earlier are left out, as the game's minimap leaves them out. Places
    -- are said from where the scanner says them from (spatial), and that point is named first
    -- when it is not the character; the party is judged from the character wherever the cursor is.
    -- The party itself comes from the game's own list (host.party), wherever its members stand:
    -- the scanner holds only what is within its range of the cursor, and a sighted player has
    -- every portrait and every member on the minimap. Without that list, the scanner's party mark.
    local FIELD_AWAY=3
    local fieldWords
    local function fieldRead()
        refresh(host.time(),true)
        if not n.scanAvailable then return nil end
        local actor=n.actor
        local units={{name=actor.name,position=copy(actor.position),side="allies",actor=true,party=true}}
        local members=host.party and host.party()
        local partyUnit={}
        for _,m in ipairs(members or {}) do
            if m.id~=actor.id and type(m.position)=="table" then
                local u={name=m.name,position=copy(m.position),side="allies",party=true,downed=m.downed,
                    target={id=m.id,entity=m.entity,position=copy(m.position)}}
                partyUnit[m.id]=u; units[#units+1]=u
            end
        end
        for _,item in ipairs(n.items) do
            local isActor=item.id==actor.id or actor.entity~=nil and item.entity~=nil and tostring(item.entity)==tostring(actor.entity)
            if characterKinds[item.kind] and not item.remembered and not item.marker and not isActor then
                local u=partyUnit[item.id]
                if u then u.item=item
                elseif not (members and item.party) then
                    units[#units+1]={name=item.name,position=copy(item.position),side=item.kind,downed=item.downed,item=item,party=item.party}
                end
            end
        end
        local from,spot=spatialFrom()
        local away=not spot and math.sqrt((from[1]-actor.position[1])^2+(from[3]-actor.position[3])^2)>FIELD_AWAY
        local fromWord=spot and T("FieldFromSpot", "From the planned spot") or away and T("FieldFromCursor", "From the cursor") or nil
        fieldWords=fieldWords or {T=T,F=F,plural=host.plural,compass=compass,length=length,
            downed=T("h371b7c23g65beg45f4g8680gbcd03907e57f", "Downed")}
        return field.read(units,from,actor.position),fromWord,units,from
    end
    -- Every person counted and where, so real fights can show whether the groups' gap is right.
    local function fieldLog(kind,units,from,said)
        local people={}
        for _,u in ipairs(units) do people[#people+1]={name=u.name,side=u.side,position=u.position,actor=u.actor,party=u.party,downed=u.downed} end
        diagnose(kind,{from=copy(from),people=people,said=said})
    end
    local function fieldSummary()
        local report,fromWord,units,from=fieldRead()
        if not report then speak(T("WorldVisibilityUnavailable", "World visibility unavailable")); return end
        local said=field.line(report,fieldWords,fromWord)
        fieldLog("field-summary",units,from,said)
        speak(said)
    end
    -- Shift+U: the same, one line each, in the menu. Each line pings its group as Period pings a
    -- creature; Enter opens a group into its members, Escape goes back, and Enter on a member
    -- chooses it in the scanner as Period would. The list is read once, when it opens.
    local function fieldList()
        local report,fromWord,units,from=fieldRead()
        if not report then speak(T("WorldVisibilityUnavailable", "World visibility unavailable")); return end
        local groups=field.rows(report,fieldWords,fromWord)
        fieldLog("field-list",units,from,groups[1].text)
        local menu
        -- A party member out of the scanner's range has no scanner item: its ping sounds on where
        -- it stands, and Enter cannot choose it in the scanner.
        local function ping(u)
            local t=u and (u.item or u.target)
            if t and n.actor then n.audio.review(t,n) end
        end
        local function member(u,ref)
            return (u.downed and (u.name.." "..fieldWords.downed) or u.name)..", "..spatial(u.position,ref)
        end
        menu={index=1,rows=groups,closed=T("FieldListClosed", "List closed"),
            read=function(row) ping(row.ping); return row.text end,
            enter=function(row)
                if row.members then
                    -- The party's members are said from the character, as its row is.
                    local ref=row.party and n.actor and copy(n.actor.position) or from
                    local list={}
                    for _,u in ipairs(row.members) do if not u.actor then list[#list+1]={text=member(u,ref),ping=u,unit=u} end end
                    if #list==0 then menuSpeak(); return end
                    table.sort(list,function(a,b) return distance(a.unit.position,ref)<distance(b.unit.position,ref) end)
                    local back=menu.index
                    menu.rows,menu.index=list,1
                    menu.escape=function()
                        menu.rows,menu.index,menu.escape=groups,back,nil
                        menuSpeak(); return true
                    end
                    menuSpeak()
                elseif row.unit and row.unit.item then
                    n.menu=nil; release()
                    n.selected=row.unit.item.id; n.tourAnchor=n.selected
                    describe(row.unit.item)
                else
                    -- Nothing to open or choose (the counts, a member out of the scanner's range):
                    -- the line again, so the key is never silent.
                    menuSpeak()
                end
            end}
        n.menu=menu; release(); n.audio.stop(); menuSpeak()
    end
    -- The key list (Ctrl+F1, both triggers, B and both triggers): the keys that matter on the world,
    -- named from the tables they are bound in, so a rebinding is said as it is. A fight adds its
    -- own keys; a modifier's list leaves out what only works in a fight while there is none.
    local HELP={"interactCursor","move","howFar","interactReview","menuReview","next","previous","categoryNext","categoryPrevious","describe","combatSummary","fieldList"}
    local HELP_FIGHT={"combatHud","combatStatus","combatOrder","combatLog","aimDetails","combatThreat"}
    local FIGHT_ONLY={combatHud=true,combatOrder=true,aimDetails=true,combatThreat=true}
    local function bindingNamed(id) for _,b in ipairs(n.bindings) do if b.id==id then return b end end end
    local function actionName(id) local b=bindingNamed(id); return b and T("WorldBinding" .. id, b.label) or id end
    local function padName(button)
        local name=keys.padNames[button]
        return name and (name[1] and T(name[1],name[2]) or name[2]) or tostring(button)
    end
    local function padChordName(chord)
        local button,modifier=keys.padParts(chord)
        if not modifier then return padName(button) end
        return F("PadChord", "%s + %s", padName(modifier), padName(button))
    end
    local function helpIds(fight)
        local ids={}
        for _,id in ipairs(HELP) do ids[#ids+1]=id end
        if fight then for _,id in ipairs(HELP_FIGHT) do ids[#ids+1]=id end end
        return ids
    end
    local function sayKeys()
        local fight=n.actor and n.actor.combat
        local lines={}
        local move={}
        for _,id in ipairs({"forward","left","backward","right"}) do
            local b=bindingNamed(id); if b and b.chords[1] then move[#move+1]=keys.label(b.chords[1]) end
        end
        lines[1]=F("KeysCursor", "%s, move the cursor", table.concat(move,", "))
        for _,id in ipairs(helpIds(fight)) do
            local b=bindingNamed(id)
            if b and #b.chords>0 then
                local names={}; for _,chord in ipairs(b.chords) do names[#names+1]=keys.label(chord) end
                lines[#lines+1]=F("PadPrompt", "%s, %s", actionName(id), table.concat(names,", "))
            end
        end
        speak(table.concat(lines,". "))
    end
    -- A chord bound to a helper only while that helper is on (the quest guide's, lead), else
    -- left free: under a held B or Back it reaches the game neither way.
    local function padWanted(entry) return not entry.lead or n.config.questHelp=="lead" end
    local function padEntries()
        local out={}
        for _,entry in ipairs(keys.padFor(n.config.padLayout)) do if padWanted(entry) then out[#out+1]=entry end end
        return out
    end
    -- An action and every pad chord that runs it (Describe: bare R3 and B + Y).
    local function padLine(entry,chords)
        local names={}; for _,chord in ipairs(chords or {entry.chord}) do names[#names+1]=padChordName(chord) end
        local line=F("PadPrompt", "%s, %s", actionName(entry.id), table.concat(names,", "))
        if entry.armed then line=line..", "..F("KeysWhileAiming", "while aiming %s", actionName(entry.armed)) end
        return line
    end
    local function sayPadKeys()
        local fight=n.actor and n.actor.combat
        -- In a fight the game's stick moves its cursor and A walks there (combat on the pad).
        local lines={fight and T("KeysPadStickFight", "Left stick, the game's cursor, A goes or acts there")
            or T("KeysPadStick", "Left stick, walk"), T("KeysPadA", "A, the game's interact on what it selects"),
            T("KeysPadX", "X, the game's menu for it")}
        -- The guide only where the pad has it (padEntries leaves it out with the helper off).
        local ids=helpIds(fight); ids[#ids+1]="guide"
        for _,id in ipairs(ids) do
            local first,chords=nil,{}
            for _,entry in ipairs(padEntries()) do
                if entry.id==id then first=first or entry; chords[#chords+1]=entry.chord end
            end
            if first then lines[#lines+1]=padLine(first,chords) end
        end
        lines[#lines+1]=F("KeysPadHolds", "Hold %s for navigation, hold %s for information. %s and both triggers name them all",
            padName("B"), padName("BACK"), padName("B"))
        speak(table.concat(lines,". "))
    end
    local function sayPadHolds()
        local fight=n.actor and n.actor.combat
        local lines,flick={},false
        for _,modifier in ipairs({"B","BACK"}) do
            for _,entry in ipairs(padEntries()) do
                local _,held=keys.padParts(entry.chord)
                if held==modifier and entry.id~="padHoldHelp" and not (FIGHT_ONLY[entry.id] and not fight) then
                    if entry.step then
                        if not flick then flick=true; lines[#lines+1]=F("KeysPadFlick", "%s + left stick, step the cursor one cell", padName(modifier)) end
                    elseif entry.tap then
                        lines[#lines+1]=F("PadPrompt", "%s, %s", T("KeysPadTap" .. (entry.label or entry.tap), entry.label or entry.tap), padChordName(entry.chord))
                    elseif entry.id then lines[#lines+1]=padLine(entry) end
                end
            end
        end
        speak(table.concat(lines,". "))
    end
    -- The pad's page of the mod settings: what the two key lists say, every chord once, in the
    -- order of the chord table, then what works on the game's screens. Names come from the same
    -- tables the chords are bound in, so a layout change is listed as it is.
    local PAD_ONLY={padHelp={"PadBindingpadHelp","Name the keys that matter here"},
        padHoldHelp={"PadBindingpadHoldHelp","Name every chord under B and the View button"}}
    padRows=function()
        local rows={}
        local function line(id,label,value) rows[#rows+1]={padKey=id,label=label,value=value} end
        line("stick",T("KeysPadStick", "Left stick, walk"))
        line("a",T("KeysPadA", "A, the game's interact on what it selects"))
        line("x",T("KeysPadX", "X, the game's menu for it"))
        local listed,flick={},false
        local entries=padEntries()
        for _,entry in ipairs(entries) do
            if entry.step then
                if not flick then
                    flick=true
                    line("flick",F("KeysPadFlick", "%s + left stick, step the cursor one cell", padName("B")))
                end
            elseif entry.tap then
                line("tap"..entry.tap,T("KeysPadTap" .. (entry.label or entry.tap), entry.label or entry.tap),padChordName(entry.chord))
            elseif entry.id and not listed[entry.id] then
                listed[entry.id]=true
                local names={}
                for _,other in ipairs(entries) do if other.id==entry.id then names[#names+1]=padChordName(other.chord) end end
                local value=table.concat(names,", ")
                if entry.armed then value=value..", "..F("KeysWhileAiming", "while aiming %s", actionName(entry.armed)) end
                local own=PAD_ONLY[entry.id]
                line(entry.id,own and T(own[1],own[2]) or actionName(entry.id),value)
            end
        end
        local view=padName("BACK")
        line("reader",F("KeysPadReader", "%s, tooltip reader", view))
        line("gameBack",F("KeysPadGameBack", "%s + Y, the game's own %s", view, view))
        return rows
    end
    function n.action(id)
        diagnose("command",{action=id})
        if id=="toggle" then n.enabled=not n.enabled; n.menu=nil; release(); n.audio.stop(); speak((n.enabled and T("NavigationFocusOn", "Navigation focus on") or T("NavigationFocusOff", "Navigation focus off"))); return end
        if not n.enabled then return end
        if id=="settings" then n.menu={index=1}; release(); n.audio.stop(); menuSpeak(); return end
        if id=="keyHelp" then sayKeys(); return end
        if id=="padHelp" then sayPadKeys(); return end
        if id=="padHoldHelp" then sayPadHolds(); return end
        if field and n.actor and id=="combatSummary" then fieldSummary(); return end
        if field and n.actor and id=="fieldList" then fieldList(); return end
        if combat then
            local actor=n.actor
            local target=activeTarget(selected())
            local handled=combat.action(id,{item=selected(),cursor=copy(n.cursor),from=copy(actor.position),
                -- What the cursor stands on, for the partial-move announcement.
                name=(cursorItem() or {}).name or (selected() or {}).questRow and target and target.name or nil,
                route=function() return host.path(actor.position,n.cursor,actor.entity) end,
                -- From wherever the character stands when asked (a goal kept across turns).
                routeTo=function(point,entity)
                    local a=n.actor; if not a then return nil end
                    return host.path(a.position,point,a.entity,entity)
                end,
                -- Where the party can stand at a point of a route, and what it costs to get
                -- there: the end of the game's own route to within 1.5 m of it. A point cut out
                -- of a long straight leg floats (live 2026-11-28: 1.45 m above the ground under
                -- it on a 41 m leg), so the ground is the game's to choose.
                ground=function(point)
                    local a=n.actor; if not a then return nil end
                    local r=host.path(a.position,point,a.entity,nil,1.5)
                    if r and r.reached and r.destination then return copy(r.destination),r.cost end
                end,
                walkTo=function(point)
                    local a=n.actor; if not a then return false end
                    local ok
                    if a.combat and host.combatMove then ok=host.combatMove(a,point) else ok=host.act(a,point,nil,true) end
                    release(); return ok
                end})
            if handled then
                -- A game command can replace what the input context is about.
                if id=="interactReview" or id=="interactCursor" or id=="move" or id=="menuReview" then release() end
                return
            end
        end
        if id=="next" or id=="previous" then browse(id=="next" and 1 or -1)
        elseif id=="categoryNext" or id=="categoryPrevious" then
            n.selected=nil
            switch("category",#categories,id=="categoryNext" and 1 or -1)
            browse(1,nil,T("WorldCategory" .. categories[n.category].id, categories[n.category].label),true)
        elseif (id=="subcategoryNext" or id=="subcategoryPrevious") and categories[n.category].id=="quests" then
            -- Inside Quest targets these step through the selected quest's own targets.
            local item=selected()
            if not item or not item.questRow then speak(T("NothingSelected", "Nothing selected")); return end
            local list=item.targets or {}
            if #list==0 then speak(T("NoQuestTarget", "no target on this level")); return end
            local _,i=activeTarget(item)
            i=(i-1+(id=="subcategoryNext" and 1 or -1))%#list+1
            n.questTarget[item.id]=list[i].id
            speak(targetText(list[i])..", "..F("TargetOf", "target %s of %s", i, #list)); n.audio.review(list[i],n)
        elseif id=="followQuest" then
            local item=selected()
            if not item or not item.questRow or not item.questId or not host.setFollowed then
                speak(T("SelectQuestToFollow", "Select a quest in Quest targets")); return
            end
            local on=host.setFollowed(item.questId,not item.followed)
            item.followed=on or nil; n.lastScan=-math.huge
            speak(on and F("QuestFollowed", "Following: %s", item.name) or F("QuestUnfollowed", "No longer following: %s", item.name))
        elseif id=="subcategoryNext" or id=="subcategoryPrevious" then
            local subs=categories[n.category].subs
            n.selected=nil
            switch("subcategory",#subs,id=="subcategoryNext" and 1 or -1)
            browse(1,nil,E(subs[n.subcategory]),true)
        elseif id=="recenter" then recenter(); speak(T("CursorAtCharacter", "Cursor at character")..", "..spatial(n.cursor,n.actor.position))
        elseif id=="position" then
            local room=host.roomAt and host.roomAt(n.cursor)
            speak(T("Cursor", "Cursor")..", "..spatial(n.cursor,n.actor.position)..(room and ", "..host.roomDescription(room) or ""))
        elseif id=="partyPosition" then speak(n.actor.name..", "..spatial(n.actor.position))
        elseif id=="reviewToCursor" then
            local item=activeTarget(selected())
            if item then
                -- An object's transform can sit inside a wall or above the floor (a door's
                -- centre); browsing from there was refused at the first step. Stand the cursor
                -- on the walkable ground at the object when there is some.
                --
                -- A quest target, or an object with no ground at it, takes the end of the game's
                -- own route instead: the nearest point the party can actually be brought to
                -- (2026-11-28: on the captive's pod, 2.3 m above its floor, Backspace said "no
                -- path"). The scanner then searches around where the party will stand.
                local spot=not item.questMarker and groundNear(item.position)
                -- In a fight the spot must be one the game can walk to: an enemy on a gallery
                -- above the party had ground under it, out of reach, and the game's A said "Not
                -- reachable" (2026-12-04, Torgga). The end of the game's own route is taken then.
                local fight=n.actor and n.actor.combat
                if spot and fight then
                    local route=reach(n.actor.position,spot,n.actor.entity)
                    if not (route and route.reached) then spot=nil end
                end
                local gap
                if not spot and n.actor then
                    local route=reach(n.actor.position,item.position,n.actor.entity,item.entity,item.near or 3)
                    if route and route.reached and route.destination then
                        spot=copy(route.destination); gap=distance(spot,item.position)
                    end
                end
                n.cursor=spot or groundNear(item.position) or copy(item.position); n.audio.lastHeight=nil
                n.lastScan=-math.huge
                -- On the pad the cursor is the layer's own until the stick or the camera moves,
                -- as after a flick (padStep). In a fight the game's hover goes there too, so the
                -- game's own A walks to it, as Backspace does: a metre short of the item, on the
                -- character's side, since A on the item itself is its action (none on an ally).
                local actor=n.actor
                if actor and actor.keyboard==false then
                    if actor.combat and actor.selector and host.aimPoint then
                        local from=actor.position
                        local dx,dz=from[1]-n.cursor[1],from[3]-n.cursor[3]
                        local d=math.sqrt(dx*dx+dz*dz)
                        if d>0.05 then
                            local short=math.min(PAD_SHORT,d)
                            local near={n.cursor[1]+dx/d*short,n.cursor[2],n.cursor[3]+dz/d*short}
                            n.cursor=surface(near,1.5) or near
                        end
                    end
                    n.padOwn={at=copy(n.padAt or actor.position),target=actor.target,from=copy(actor.position)}
                    if actor.combat and actor.selector and host.aimPoint then
                        n.padOwn.aim=copy(n.cursor); host.aimPoint(n.padOwn.aim)
                    end
                    diagnose("pad-cursor-to-target",{item=item.name,cursor=copy(n.cursor),aim=n.padOwn.aim~=nil})
                end
                local text=F("CursorOnTarget", "Cursor on %s", item.name)
                if gap and gap>1 then text=text..", "..F("NearestReachable", "nearest reachable point, %s from it", length(gap))
                elseif not spot and (item.questMarker or fight) then text=text..", "..T("NoRoute", "no route") end
                speak(text)
            else speak(T("NothingSelected", "Nothing selected")) end
        elseif id=="move" then walk()
        elseif id=="interactReview" then interact(selected())
        elseif id=="menuReview" then
            local item=selected()
            -- The object's menu aims at the object; a stepped cell's aim would take it over.
            dropPadAim()
            if not item then speak(T("NothingSelected", "Nothing selected"))
            elseif not host.contextMenu or not host.contextMenu(item) then speak(T("GameMenuUnavailable", "Game menu unavailable")) end
        elseif id=="guide" then guideWalk()
        elseif id=="stopWalk" then stopWalk()
        elseif id=="howFar" then howFar()
        elseif id=="interactCursor" then
            refresh(host.time(),true)
            local item=cursorItem()
            if item then interact(item)
            else
                local ground=surface(n.cursor,0.4)
                if not ground then speak(T("UnexploredOrBlocked", "Unexplored or blocked")); return end
                local ok,reason=host.act(n.actor,ground,nil,false)
                speak((ok and T("ActionAtCursor", "Action at cursor") or reason or T("InteractionUnavailable", "Interaction unavailable"))); release()
            end
        elseif id=="where" or id=="describePlace" then
            local room=host.roomAt and host.roomAt(n.cursor)
            local fogged=host.fogAt and host.fogAt(n.cursor)==false
            speak((host.place(n.cursor,n.actor) or T("LocationUnknown", "Location unknown"))..(room and ", "..host.roomDescription(room) or "")
                ..(fogged and ", "..T("Unexplored", "unexplored") or ""))
        elseif id=="describe" then
            local item=selected(); speak(item and host.description(item) or T("NothingSelected", "Nothing selected"))
        elseif id=="inspectReview" or id=="inspectCursor" then
            local item=id=="inspectReview" and selected() or cursorItem()
            if not item or not host.inspect(item) then speak(T("InspectionUnavailable", "Inspection unavailable")) end
            release()
        elseif id=="upFloor" or id=="downFloor" then
            local dir=id=="upFloor" and 1 or -1; local best
            for _,height in ipairs(host.heights(n.cursor[1],n.cursor[3]) or {}) do
                if (height-n.cursor[2])*dir>0.2 and (not best or (height-best)*dir<0) then
                    local sample=surface({n.cursor[1],height,n.cursor[3]},0.3)
                    if sample then best=sample[2] end
                end
            end
            if best then n.cursor[2]=best; n.audio.lastHeight=nil; n.lastScan=-math.huge; speak((dir>0 and T("SurfaceAbove", "Surface above") or T("SurfaceBelow", "Surface below"))..", "..spatial(n.cursor,n.actor.position))
            else speak((dir>0 and T("NoWalkableSurfaceAbove", "No walkable surface above") or T("NoWalkableSurfaceBelow", "No walkable surface below"))) end
        elseif id=="mark" then
            if not n.config.marks then speak(T("MarksOff", "Marks are off in the navigation settings")); return end
            local item=selected()
            if item and item.mark then
                host.removeMark(item.id); n.selected=nil; n.lastScan=-math.huge
                speak(F("MarkRemoved", "Mark removed: %s", item.name))
            else
                -- A mark goes where the exploration cursor stands, named after the object there
                -- or the room around it.
                local spot=surface(n.cursor,0.6) or copy(n.cursor)
                local there=cursorItem()
                local room=host.roomAt and host.roomAt(spot)
                local label=there and not there.mark and there.name or room and host.roomDescription(room,true) or nil
                local mark=host.addMark(spot,label); n.lastScan=-math.huge
                speak(F("MarkPlaced", "Mark placed: %s", mark.name)..", "..spatial(spot,n.actor.position))
            end
        elseif id=="ping" then local item=activeTarget(selected()); if item then n.audio.review(item,n) else speak(T("NothingSelected", "Nothing selected")) end
        elseif id=="overlay" then
            n.overlay=n.overlay=="continuous" and "steps" or n.overlay=="steps" and "off" or "continuous"
            n.audio.stop(); speak(T("NavigationOverlay", "Navigation overlay")..", "..E(n.overlay))
        elseif id=="wallMode" or id=="sonarMode" then
            local key=id=="wallMode" and "walls" or "sonar"
            -- "changes" sits before "continuous", so continuous still turns off in one press.
            n.config[key]=n.config[key]=="off" and "moving"
                or key=="walls" and n.config[key]=="moving" and "changes"
                or (n.config[key]=="moving" or n.config[key]=="changes") and "continuous" or "off"
            save(); speak((id=="wallMode" and T("WallTones", "Wall tones") or T("Sonar", "Sonar"))..", "..E(n.config[key]))
        elseif id=="turnStepLeft" or id=="turnStepRight" then
            n.facing=((math.floor(n.facing/45)+(id=="turnStepLeft" and -1 or 1))*45)%360
            speak(T("Facing", "Facing").." "..spatial({n.cursor[1]+math.sin(n.facing*math.pi/180),n.cursor[2],n.cursor[3]+math.cos(n.facing*math.pi/180)}))
        else
            local previous=id:match("^(.-)Previous$")
            local group=previous or id
            if matches(group,"all") and (characterKinds[group] or objectKinds[group] or group=="markers" or group=="unexplored" or group=="exits") then browse(previous and -1 or 1,group) end
        end
    end
    -- Each command is timed into the tick that ran it (a slow tick names it).
    do
        local act=n.action
        local function timed(id,started,...) tally("commands",clock()-started,id); return ... end
        function n.action(id) return timed(id,clock(),act(id)) end
    end
    -- One cell of the cursor grid (dx right, dz forward, turned to the facing's 45-degree
    -- sector), with WrathAccess's cell readout. Held step keys repeat it; on the pad, B and a
    -- flick of the left stick give exactly one.
    local function step(dx,dz,now)
        local r=math.floor((n.facing+22.5)/45)*45*math.pi/180
        dx,dz=dx*math.cos(r)+dz*math.sin(r),-dx*math.sin(r)+dz*math.cos(r)
        local from=n.cursor
        local intended={from[1]+dx*n.config.step,from[2],from[3]+dz*n.config.step}
        intended[1]=n.gridOrigin[1]+math.floor((intended[1]-n.gridOrigin[1])/n.config.step+0.5)*n.config.step
        intended[3]=n.gridOrigin[3]+math.floor((intended[3]-n.gridOrigin[3])/n.config.step+0.5)*n.config.step
        local ground=surface(intended,10)
        n.stepFrom=copy(from)
        n.cursor=ground or intended; n.lastMoveStepped=true
        refresh(now,true)
        -- WrathAccess's cell readout: where from the party; the ground; fog; what is here.
        local parts={spatial(n.cursor,n.actor.position)}
        local floor,fogged=host.surface(n.cursor)
        if not floor then parts[#parts+1]=T("NotWalkable", "not walkable")
        else
            -- The radar's bands: walked up to the character's climb height, then an edge down
            -- (no way back up), a fall where the drop hurts, and too high up.
            local dy=floor[2]-n.stepFrom[2]
            local climb=n.actor.climbHeight or 2.1
            local fall=host.extraData and host.extraData("FallDamageMinimumDistance",4) or 4
            if dy<-fall then parts[#parts+1]=F("FallDrop", "fall damage, drop %s", length(-dy))
            elseif dy<-climb then parts[#parts+1]=F("EdgeDrop", "edge, drop %s", length(-dy))
            elseif dy>climb then parts[#parts+1]=F("TooHighUp", "too high to climb, up %s", length(dy))
            elseif dy>0.15 then parts[#parts+1]=F("WalkableUp", "walkable, up %s", length(dy))
            elseif dy<-0.15 then parts[#parts+1]=F("WalkableDown", "walkable, down %s", length(-dy))
            else parts[#parts+1]=T("Walkable", "walkable") end
        end
        if fogged or host.fogAt and host.fogAt(n.cursor)==false then parts[#parts+1]=T("FogOfWar", "fog of war") end
        local names={}
        for _,item in ipairs(n.items) do
            if math.abs(n.cursor[2]-item.position[2])<0.8 and distance(n.cursor,item.position)<=math.max(n.config.step/2,math.min(2.5,item.radius or 0.7)) then
                names[#names+1]=item.name
            end
        end
        if #names>0 then parts[#parts+1]=table.concat(names,", ") end
        speak(table.concat(parts,"; "))
        return not same(from,n.cursor)
    end
    -- B and a flick of the left stick (the extender's PadInput): one step of Shift+W, A, S, D.
    -- On the pad the cursor is otherwise the game's: a stepped cursor stays while the game's
    -- own spot, its d-pad target and the character stay put. In a fight on our turn the game's
    -- hover is put on it, so the game's A acts there, as Enter does on the keyboard.
    local function padStep(dx,dz)
        if not n.actor or n.overlay=="off" then return end
        local now=host.time()
        n.padOwn=n.padOwn or {at=copy(n.padAt or n.cursor),target=n.actor.target,from=copy(n.actor.position)}
        if step(dx,dz,now) then n.padStepped=true end
        if n.actor.combat and n.actor.selector and host.aimPoint then n.padOwn.aim=copy(n.cursor); host.aimPoint(n.padOwn.aim) end
        diagnose("pad-step",{step={dx,dz},cursor=copy(n.cursor),aim=n.padOwn.aim~=nil})
    end
    local function movement(dt,now)
        if n.overlay=="off" then return false end
        local held=n.held
        local turning=(held.turnRight and 1 or 0)-(held.turnLeft and 1 or 0)
        if turning~=0 then
            local old=math.floor((n.facing+22.5)/45)%8; n.facing=(n.facing+turning*90*dt)%360
            if old~=math.floor((n.facing+22.5)/45)%8 then
                n.audio.cue("compass_north",n.cursor,{n.cursor[1],n.cursor[2],n.cursor[3]+6},n.facing,n.config.volume)
            end
        end
        local secondary=held.stepForward or held.stepBackward or held.stepLeft or held.stepRight
        local dx=(held[secondary and "stepRight" or "right"] and 1 or 0)-(held[secondary and "stepLeft" or "left"] and 1 or 0)
        local dz=(held[secondary and "stepForward" or "forward"] and 1 or 0)-(held[secondary and "stepBackward" or "backward"] and 1 or 0)
        if dx==0 and dz==0 then n.stepAt=0; return false end
        local stepped=(n.overlay=="steps")~=not not secondary
        if stepped then
            if now<n.stepAt then return true end
            n.stepAt=now+(n.stepAt==0 and 0.35 or 0.1)
            return step(dx,dz,now)
        end
        local r=n.facing*math.pi/180
        dx,dz=dx*math.cos(r)+dz*math.sin(r),-dx*math.sin(r)+dz*math.cos(r)
        local scale=n.config.speed*dt/math.sqrt(dx*dx+dz*dz)
        local from=n.cursor
        local intended={from[1]+dx*scale,from[2],from[3]+dz*scale}
        local traced=host.trace(from,intended)
        -- A blocked diagonal carries on along whichever axis is free (WrathAccess).
        if traced and same(traced,from) and dx~=0 and dz~=0 then
            traced=host.trace(from,{intended[1],from[2],from[3]})
            if same(traced,from) then traced=host.trace(from,{from[1],from[2],intended[3]}) end
        end
        n.cursor=traced or from; n.lastMoveStepped=false
        return not same(from,n.cursor)
    end
    local function publish()
        local chords={}
        if n.menu then
            if n.menu.capture then
                chords=captureChords
            else for _,key in ipairs({"UP","DOWN","LEFT","RIGHT","RETURN","KP_ENTER","ESCAPE","SPACE","HOME","END"}) do chords[#chords+1]=keys.chord(key) end end
        else
            for _,binding in ipairs(n.bindings) do
                if n.enabled or binding.id=="toggle" then for _,chord in ipairs(binding.chords) do chords[#chords+1]=chord end end
            end
        end
        n.context="world/"..n.actor.context.."/"..n.serial
        if n.actor.keyboard~=false then host.publish(n.context,chords) end
        if not host.padPublish then return end
        local pads={}
        if n.menu then for chord in pairs(n.padMenu) do pads[#pads+1]=chord end
        elseif n.enabled then
            if n.padLayout~=n.config.padLayout then
                n.padLayout,n.padmap=n.config.padLayout,{}
                for _,entry in ipairs(keys.padFor(n.padLayout)) do n.padmap[entry.chord]=entry end
            end
            -- Bare buttons only on the plain world HUD: aiming, d-pad left and right are the game's
            -- target cycle. Up and down stay ours while an action is readied (not on the radial).
            local aiming=n.actor.armed and not n.actor.radials
            for chord,entry in pairs(n.padmap) do
                if padWanted(entry) and (not entry.plain or n.actor.plain or (entry.aiming and aiming)) then pads[#pads+1]=chord end
            end
        end
        n.padContext="pad/"..n.context
        host.padPublish(n.padContext,pads)
    end
    -- Pad chords run the same actions as their keys; in settings, bare buttons stand for keys.
    local function padPoll()
        local context=n.padContext
        for _=1,32 do
            local eventContext,chord=host.padPoll()
            if not eventContext then break end
            if eventContext==context then
                if n.menu then
                    local key=n.padMenu[chord]; if key then menuKey(key,false) end
                else
                    local entry=n.padmap and n.padmap[chord]
                    if entry and not padWanted(entry) then entry=nil end
                    local id=entry and (entry.armed and combat and combat.armed and entry.armed or entry.id)
                    if entry and entry.step then padStep(entry.step[1],entry.step[2])
                    elseif entry and entry.tap then
                        local ok=host.padTap and host.padTap(keys.padButtons[entry.tap])
                        diagnose("pad-tap",{button=entry.tap,chord=chord,accepted=ok==true})
                    elseif id then n.action(id); diagnose("pad-command-result",{action=id,chord=chord}) end
                end
                if not n.actor or context~="pad/world/"..n.actor.context.."/"..n.serial then break end
            end
        end
    end
    local tickBody
    -- The glossary's sound and the graph's key capture, before the world's own tick: both run
    -- in the Options, where the world has no character and its tick ends at once.
    local function settingsTick(now)
        local s=n.sample
        if s and not s.played and now>=s.at then
            s.played,s.untilAt=true,now+SAMPLE_HOLD
            host.audioActive(true)
            for _,name in ipairs(s.entry.sounds) do host.cue(name,n.config.volume,s.entry.pan or 0,s.entry.pitch or 1) end
        elseif s and s.played and now>=s.untilAt then n.sample=nil
        elseif s and s.played then host.audioActive(true) end
        local l=n.listening
        if not l then return end
        host.publish(l.context,captureChords)
        for _=1,32 do
            local context,chord,repeated=host.poll()
            if not context then break end
            if context==l.context and not repeated then
                local result=settings.capture(l.id,chord)
                if result and result~="conflict" then n.listening=nil; host.release() end
                if result then l.done(result) end
                if not n.listening then break end
            end
        end
    end
    function n.tick()
        watch={start=clock(),parts={}}; watch.last=watch.start
        settingsTick(host.time())
        tickBody()
        lap("rest"); report()
    end
    function tickBody()
        local actor=host.context()
        lap("context")
        if watch then watch.contextParts=host.contextParts end
        if not actor then
            if n.actor then release(); n.audio.stop() end
            forgetPad(); n.actor=nil; n.menu=nil; n.lastTime=nil; return
        end
        local now=host.time()
        if not n.actor or actor.context~=n.actor.context then
            release(); dropPadAim(); n.actor=actor; recenter(); n.items={}; n.view={}; n.selected=nil; n.menu=nil; n.trapsSaid={}
        else n.actor=actor end
        if host.keepNorth then host.keepNorth(n.config.northUp~=false) end
        -- On the pad the layer moves no cursor of its own: the cursor is where the game's camera
        -- looks in its pan mode (left stick click), else the character; the listener faces the
        -- way the camera does (controller plan 5a).
        local padMoved=false
        if actor.keyboard==false then
            -- Not the view in a fight: the game swings it onto whoever acts there. But on our
            -- turn the game's selector is up, moved by the left stick, and A walks to it: the
            -- cursor follows it, as W, A, S, D move the keyboard's (2026-12-03).
            local aim=actor.combat and actor.selector or not actor.combat and actor.aim or nil
            local at=aim and (surface(aim,3) or aim) or actor.position
            -- A flick-stepped cursor is given back when the game's spot, its d-pad target or the
            -- character moves, or our turn's selector goes.
            local own=n.padOwn
            if own and (distance(own.at,at)>=0.05 or own.target~=actor.target or distance(own.from,actor.position)>=0.5
                or own.aim and not (actor.combat and actor.selector)) then
                dropPadAim()
            elseif own and own.aim and host.aimPoint then host.aimPoint(own.aim) end
            n.padAt=copy(at)
            -- Aiming, the game jumps its selector onto the target it picks; the keyboard's cursor
            -- stays where it was while period and comma choose, so the pad's does too. A move the
            -- left stick made is followed while aiming as well, so a spot can be planned with an
            -- action readied (2026-12-06; held still for every move since 1336678).
            local aiming=actor.combat and combat and combat.armed~=nil
            if aiming and actor.stick and not n.padAimLogged then
                n.padAimLogged=true
                diagnose("pad-aim-stick",{selector=actor.selector and copy(actor.selector) or nil,cursor=copy(n.cursor),armed=combat.armed and combat.armed.name})
            elseif not actor.stick then n.padAimLogged=nil end
            -- Only a push made with the action already readied and the radial shut: the stick
            -- that points on the radial is the same stick, and the selector jumps onto the
            -- target right after the pick.
            if aiming and actor.stick and not actor.radials then n.padAimSteering=true
            elseif not n.padSteering then n.padAimSteering=nil end
            if aiming and n.padAimSteering and aim~=nil then aiming=false end
            -- The cursor follows the camera's spot always, but speaks only for a move the left
            -- stick made: from the push until it has rested after the stick is let go. The game
            -- moves that spot by itself too (onto whoever acts, back to the character, onto the
            -- target after an action), and those moves would be said over the turn and the log.
            if actor.stick then n.padSteering=true end
            if not n.padOwn and not aiming and not same(n.cursor,at) then
                padMoved=aim~=nil and n.padSteering==true and distance(n.cursor,at)>=0.05
                -- Each glide the game made on its own is logged once, where it began.
                if not padMoved and aim~=nil and distance(n.cursor,at)>=0.05 then
                    if now-(n.padQuietAt or -math.huge)>=PAD_SETTLE then
                        diagnose("pad-follow-quiet",{from=copy(n.cursor),to=copy(at),combat=actor.combat==true})
                    end
                    n.padQuietAt=now
                end
                -- The height tone counts on along a glide (the stick's pan, the character
                -- walking); a jump onto another spot starts it over, as the radar does.
                if distance(n.cursor,at)>3 then n.audio.lastHeight=nil end
                n.cursor=copy(at)
            end
            if padMoved then n.padMovedAt=now; n.lastMoveStepped=false
            elseif n.padSteering and not actor.stick and (n.padMovedAt==nil or now-n.padMovedAt>=PAD_SETTLE) then
                n.padSteering=nil
            end
            if actor.yaw then n.facing=actor.yaw end
            -- Walking with the left stick out of a fight moves and looks at once, and the party
            -- follows: the game's target passes from one companion to the next, and their earcons
            -- would play over the walk. The stick pushed with the camera on the
            -- character, or the character still on its way, counts as walking, until it has stood
            -- PAD_SETTLE. A panned camera or a fight's cursor searching a world that stands still
            -- keeps its earcons.
            local walking=not actor.combat and (actor.stick and actor.aim==nil
                or n.padFrom~=nil and distance(n.padFrom,actor.position)>=0.02)
            n.padFrom=copy(actor.position)
            if walking then n.padWalkedAt=now end
            n.padWalking=n.padWalkedAt~=nil and now-n.padWalkedAt<PAD_SETTLE
            -- The game's own target cycle (the d-pad): each new target is said as period and
            -- comma say a creature, with the combat preview after it, and nothing while it stays.
            -- What the game writes under its cursor is not read: the game rewrites it by itself
            -- at the start of a turn and after every action, which would cut the combat log off.
            local key=actor.target~=nil and tostring(actor.target) or nil
            local moved=key~=n.padTargetKey
            if moved then
                n.padTargetKey=key
                if actor.target~=nil and not n.describeEntity(actor.target,n.padWalking) then
                    speak(host.entityName and host.entityName(actor.target) or T("h036798aag09c4g43abg9d5dg1e2c5153d973", "target"))
                end
            end
            -- A press of previous or next target (d-pad left, right) is said by the target change
            -- above, and only there, whenever the game's cycle holds more than one: the game
            -- moves its target a few frames after the press, so reading on the press would say
            -- the old target first. A cycle that cannot change
            -- is said on the press itself, by the game's own count of what it holds: none is
            -- "no target", and one already held is said again (the pad's general rule, as
            -- a11y-graph-nav on screens). Out of a fight that one target may be only hovered,
            -- with no Selection (Mage Armour by Gale).
            -- The game's A on its target with an action readied: a target the game will not take
            -- is refused in silence, so the game's reason is said, as I says it on the keyboard.
            -- Only once the action has stood readied with the radial shut a tick: the A that
            -- picks it on the radial aims at the character itself.
            if actor.confirm and n.padReadied==actor.armed and combat and combat.padConfirm then combat.padConfirm() end
            n.padReadied=not actor.radials and actor.armed or nil
            local serial,button
            if host.padNavPress then serial,button=host.padNavPress() end
            if serial and serial~=n.padPressSeen then
                local fresh=n.padPressSeen~=nil
                n.padPressSeen=serial
                local current=actor.target or actor.hovered
                if fresh and actor.armed and not moved and (button=="DPadLeft" or button=="DPadRight") then
                    if actor.selectable==0 then speak(T("CombatNoTarget", "No target"))
                    elseif actor.selectable==1 and current~=nil then n.describeEntity(current) end
                end
            end
        else forgetPad() end
        lap("pad")
        if host.padEnabled and n.padEnabled~=n.config.padChords then
            n.padEnabled=n.config.padChords; host.padEnabled(n.padEnabled)
            -- Switched off from the pad's own settings: nothing could close them then.
            if not n.padEnabled and actor.keyboard==false then n.menu=nil end
        end
        local dt=math.max(0,math.min(0.05,n.lastTime and now-n.lastTime or 0)); n.lastTime=now
        watchWalk(now)
        watchPassage(now)
        watchJump(now)
        -- Standing in a hazard (fire, acid, a poison cloud): said once on stepping in.
        if host.hazardAt and now-(n.hazardCheckAt or -math.huge)>=0.5 then
            n.hazardCheckAt=now
            local name=host.hazardAt(n.actor.position)
            if name and name~=n.standingIn then speak(F("StandingInHazard", "Standing in: %s",name)) end
            n.standingIn=name
        end
        lap("walk and hazard")
        publish()
        lap("publish")
        local context=n.context
        local pressedHeld={}
        for _=1,96 do
            local eventContext,chord,repeated=host.poll()
            if not eventContext then break end
            if eventContext==context then
                if n.menu then menuKey(chord,repeated)
                else
                    local binding=n.keymap[chord]
                    if binding and not binding.held and (not repeated or binding.repeatable) then
                        n.action(binding.id); diagnose("command-result",{action=binding.id,chord=chord})
                    elseif binding and binding.held and not repeated then
                        pressedHeld[chord]=true
                        diagnose("held-key",{action=binding.id,chord=chord})
                    end
                end
                if n.context~=context or not n.actor or context~="world/"..n.actor.context.."/"..n.serial then break end
            end
        end
        lap("keys")
        if host.padPoll and n.actor then padPoll() end
        lap("pad chords")
        n.held={}
        for _,chord in ipairs(host.held() or {}) do
            local binding=n.keymap[chord]; if binding then n.held[binding.id]=true end
        end
        local tapped=false
        if n.context==context and not n.menu then
            -- A complete press/release can arrive between two game ticks. The
            -- broker still queued that press; give it one frame of movement.
            for chord in pairs(pressedHeld) do
                local binding=n.keymap[chord]
                if binding and not n.held[binding.id] then n.held[binding.id]=true; tapped=true end
            end
        end
        -- A walk the mod started stops at the first press of a cursor key, as the player's
        -- autowalks in other games stop at a movement key (the player's wish, 2026-12-12): there
        -- was no way to call the party back but Shift+Delete. The cursor still moves as ever.
        local cursorKeys=n.held.forward or n.held.backward or n.held.left or n.held.right
            or n.held.stepForward or n.held.stepBackward or n.held.stepLeft or n.held.stepRight
        if cursorKeys and not n.cursorKeysHeld and n.walkWatch and n.actor and not n.actor.combat
            and n.context==context and not n.menu then stopWalk() end
        n.cursorKeysHeld=cursorKeys
        if n.enabled and not n.menu then
            -- The pad's cursor is the camera's, read every 0.2 s: it counts as moving until it
            -- has stood still a little longer, so what settling says comes once, when the stick
            -- rests, and not after every reading (only once was heard, 2026-12-03).
            local padGliding=n.padMovedAt~=nil and now-n.padMovedAt<PAD_SETTLE
            local moved=movement(tapped and math.max(dt,1/60) or dt,now) or padMoved or padGliding or n.padStepped==true
            n.padStepped=nil
            lap("movement")
            local attempting=n.held.forward or n.held.backward or n.held.left or n.held.right
                or n.held.stepForward or n.held.stepBackward or n.held.stepLeft or n.held.stepRight
            local outcome=attempting and (moved and "moving" or "blocked") or "idle"
            if outcome~=n.lastMovementOutcome or attempting and now-(n.lastMovementDiagnostic or -math.huge)>=2 then
                diagnose("cursor-movement",{outcome=outcome,held=n.held,dt=dt,trace=host.lastTrace})
                n.lastMovementOutcome=outcome; n.lastMovementDiagnostic=now
            end
            refresh(now,false)
            lap("refresh")
            -- Crossing into another room is said once, without cutting off other speech, and
            -- not on ground the fog still hides (WH40KRTAccess).
            local fogged=moved and host.fogAt and host.fogAt(n.cursor)==false
            local room=moved and not fogged and host.roomAt and host.roomAt(n.cursor)
            if room and room.id~=n.roomId then
                if n.roomId then speak(host.roomDescription(room),false) end
                n.roomId=room.id
            end
            -- Footsteps (WrathAccess's terrain sound under the cursor): the game's own step on
            -- the ground's material each 0.75 m the cursor travels, so its pace is heard. Not
            -- while the character itself walks, whose real steps play then (on the pad the
            -- cursor is the walking character), and not across a jump of the cursor.
            local footFrom,footActor=n.footFrom,n.footActor
            n.footFrom,n.footActor=copy(n.cursor),copy(n.actor.position)
            if n.config.footsteps and moved and footFrom and host.footstep
                and not (footActor and distance(footActor,n.actor.position)>0.02) then
                local d=distance(footFrom,n.cursor)
                n.footTravel=d>3 and 0 or (n.footTravel or 0)+d
                if n.footTravel>=0.75 then
                    n.footTravel=0
                    local material=host.groundMaterial and host.groundMaterial(n.cursor)
                    local level=FOOTSTEP_LEVELS[n.config.footstepVolume] or "Medium"
                    local posted=material and host.footstep(material,level) or false
                    -- Each change of material, or of the game's answer, is logged once.
                    local said=tostring(material)..":"..tostring(posted)
                    if said~=n.footLogged then
                        n.footLogged=said
                        diagnose("footstep",{material=material,level=level,posted=posted})
                    end
                end
            end
            -- Earcons while gliding: crossing the fog boundary, entering and leaving an
            -- object's footprint (WrathAccess fog_enter/fog_exit, object_enter/object_exit).
            if moved and now-(n.cueAt or -math.huge)>=0.1 then
                n.cueAt=now
                local fog=host.fogAt and host.fogAt(n.cursor)
                if fog~=nil and n.inFog~=nil and (fog==false)~=n.inFog then
                    n.audio.cue(fog==false and "fog_enter" or "fog_exit",n.cursor,n.cursor,n.facing,n.config.volume)
                end
                if fog~=nil then n.inFog=fog==false end
                -- The party stands round the cursor wherever it starts: passing over it is as
                -- quiet as its sonar (a11y-world-audio), unless the scanner is on Characters.
                local under=cursorItem(); if under and under.party and not n.partyAudible then under=nil end
                local id=under and under.id
                if id~=n.underId then
                    n.audio.cue(id and "object_enter" or "object_exit",n.cursor,under and under.position or n.cursor,n.facing,n.config.volume)
                    n.underId=id
                end
                -- Crossing onto a dangerous surface plays the hazard sound, crossing off it the
                -- same sound lower, so a quick sweep hears where each patch begins and ends
                -- (the player's design, 2026-12-09: no loop, no name).
                local hazard=host.hazardAt and host.hazardAt(n.cursor)~=nil
                if n.config.hazardCues and n.onHazard~=nil and hazard~=n.onHazard then
                    n.audio.cue("hazard-zone",n.cursor,n.cursor,n.facing,n.config.volume,hazard and 1 or 0.7)
                    n.hazardCueAt=now
                end
                n.onHazard=hazard
            end
            lap("room and cues")
            if n.wasMoving and not moved then
                -- On settling on a dangerous surface, its sound once more: the spot the party
                -- would be sent to. Not twice when the crossing itself has just sounded.
                if n.config.hazardCues and host.hazardAt and host.hazardAt(n.cursor) and now-(n.hazardCueAt or -math.huge)>=0.3 then
                    n.audio.cue("hazard-zone",n.cursor,n.cursor,n.facing,n.config.volume)
                end
                -- On settling, the object under the cursor, only when it changed.
                local item=cursorItem()
                if item and item.id~=n.settledId then describe(item) end
                n.settledId=item and item.id
                -- Resting on the character itself is no place to walk to: the game finds no
                -- route to the ground it stands on, which was said as "No path to cursor"
                -- (heard 2026-12-04).
                -- In a fight, a reachable resting place is the planned spot, with an action
                -- readied or not (2026-12-06): a target's preview then answers from there
                -- (a11y-combat's planSpot, the pad's first Backspace). Resting on the character
                -- gives it up.
                -- With an action readied that is used at the ground (Jump), the resting place is
                -- where it goes, not a walk: no planned spot and no route; a11y-combat's restAt
                -- below says the game's answer for the point (heard 2026-12-09: the walking route
                -- said at every rest while aiming a jump).
                local atGround=n.actor.combat and combat and combat.aimsAtGround and combat.aimsAtGround()
                local planning=n.actor.combat and combat and combat.planSpot and not atGround
                if planning and item and item.id==n.actor.id then combat.clearSpot() end
                if n.actor.combat and not atGround and not (item and item.id==n.actor.id) then
                    local route=host.path(n.actor.position,n.cursor,n.actor.entity)
                    if planning then
                        local reach=route and route.reached and (not n.actor.movement or route.cost<=n.actor.movement+0.05)
                        if reach then combat.planSpot(copy(n.cursor)) else combat.clearSpot() end
                    end
                    -- After a step it follows the cell readout instead of cutting it off. A hazard
                    -- the walk there ends in or crosses follows, where it can still change the
                    -- choice (WH40KRTAccess's path preview).
                    local hazard=route and route.reached and host.hazardOnRoute and host.hazardOnRoute(route.nodes,n.actor.position)
                    speak(route and route.reached and (T("PathLength", "Path length")..", "..length(route.cost)
                        ..(n.actor.movement and ", "..T("RemainingMovement", "Remaining movement")..", "..length(n.actor.movement) or "")
                        ..hazardPart(hazard)) or T("NoPathToCursor", "No path to cursor"),
                        not n.lastMoveStepped)
                end
                -- With an area spell readied, who the area would catch where the cursor rests
                -- (a11y-combat's restAt), queued after the path once the game has aimed there;
                -- on the creature aimed at, its preview stays the answer.
                if combat and combat.restAt then combat.restAt(copy(n.cursor),item and item.id) end
                -- Hidden, in a fight or not: what the spot would be like, queued after the rest.
                local stealth=host.stealthAt and host.stealthAt(n.cursor,n.items)
                if stealth then
                    local text=stealthText(stealth)
                    if text then speak(text,false) end
                else n.stealthLight=nil end
            end
            lap("settle")
            -- "While moving" includes pressing against a wall, so the cue
            -- explaining the stop remains audible while movement is attempted.
            n.wasMoving=moved; n.audio.tick(n,now,moved or not not attempting)
            lap("audio")
        elseif not n.sample then n.audio.stop() end
    end
    -- For the pad's left stick (a11y-pad onAxis): a walk the mod watches, and stopping it.
    function n.walking() return n.walkWatch~=nil and n.actor~=nil and not n.actor.combat end
    function n.stopWalk() if n.walking() then stopWalk() end end
    function n.stop()
        release(); dropPadAim(); n.audio.stop(); n.actor=nil; n.menu=nil
        if host.keepNorth then host.keepNorth(false) end
    end
    function n.status() return {active=n.actor~=nil and n.enabled,keyboard=n.actor~=nil and n.actor.keyboard~=false,cursor=n.cursor and copy(n.cursor),selected=n.selected,
        facing=n.facing,overlay=n.overlay,items=#n.items,settings=n.menu~=nil,scanAvailable=n.scanAvailable,
        category=categories[n.category].id,subcategory=categories[n.category].subs[n.subcategory],
        audio={walls=n.config.walls,sonar=n.config.sonar,volume=n.config.volume}} end
    n.spatial=spatial; n.refresh=function() refresh(host.time(),true) end
    return n
end
return M
