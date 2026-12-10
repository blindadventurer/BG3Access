local root=assert(arg[1]); local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local R,Audio=module("a11y-world-radar"),module("a11y-world-audio")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local function has(list,item) for _,v in ipairs(list) do if v==item then return true end end return false end
local function count(list,item) local n=0; for _,v in ipairs(list) do if v==item then n=n+1 end end return n end
-- Drawn maps, one character per 0.5 m tile, top row north: "." floor, "#" wall, "D" closed
-- door, "v" floor 1 m lower, "u" 3 m lower, "x" 5 m lower, "^" 1.5 m higher, "H" 3 m higher,
-- " " no floor, "F" floor the layer reports as a hazard.
local function drawn(rows)
    local cells,R0={},#rows
    for r,line in ipairs(rows) do for c=1,#line do cells[((c-1)*0.5+0.25)..","..((R0-r)*0.5+0.25)]=line:sub(c,c) end end
    local g={}
    local level={v=-1,u=-3,x=-5,["^"]=1.5,H=3}
    function g.heights(x,z) local ch=cells[x..","..z]; if not ch or ch==" " then return nil end return {level[ch] or 0} end
    function g.flags(x,_,z)
        local ch=cells[x..","..z]; if not ch or ch==" " then return nil end
        if ch=="#" then return {WalkBlock=true} elseif ch=="D" then return {DoorItemBlock=true} elseif ch=="F" then return {Danger=true} end
        return {}
    end
    function g.at(c,r) return {(c-1)*0.5+0.25,0,(R0-r)*0.5+0.25} end
    return g
end
-- Run from tile (c1,r1) to (c2,r2) at 3.75 m/s, a poll every 50 ms, then ten polls standing.
-- The sounding events as "kind direction".
local function run(radar,g,c1,r1,c2,r2,t0,nav,facing)
    local a,b=g.at(c1,r1),g.at(c2,r2)
    local d=math.sqrt((b[1]-a[1])^2+(b[3]-a[3])^2)
    local steps=math.max(1,math.ceil(d/(3.75*0.05)))
    local heard,all,t={},{},t0 or 0
    for i=0,steps+10 do
        local f=math.min(1,i/steps)
        for _,e in ipairs(radar.poll(g,nav,{a[1]+(b[1]-a[1])*f,0,a[3]+(b[3]-a[3])*f},facing or 0,t)) do
            all[#all+1]=e
            if e.kind~="first" and e.kind~="held" and e.kind~="mark" then heard[#heard+1]=e.kind.." "..e.dir end
        end
        t=t+0.05
    end
    return heard,all,t
end
local band={probeShape="band"}
-- A corridor 1.5 m wide running north to an end wall, a doorway east halfway, a closed door west.
local corridor=drawn({
    "################","####...#########","###D...#########","###D...#########","####...#########",
    "####............","####............","####...#########","####...#########","####...#########",
    "####...#########","####...#########","####...#########","####...#########","####...#########","####...#########"})
do
    local radar=R.new(band)
    local events=radar.poll(corridor,nil,corridor.at(6,15),0,0)
    local silent=true; for _,e in ipairs(events) do if e.kind~="first" then silent=false end end
    check(#events==4 and silent,"the first poll takes four silent readings")
    local S=radar.state
    check(S[1].confirmed=="open" and S[3].confirmed=="wall" and S[4].confirmed=="wall","in the corridor ahead is open, both sides walls: "..radar.describe())
end
do
    local radar=R.new(band)
    local heard=run(radar,corridor,6,15,6,2)
    check(has(heard,"open east") and has(heard,"wall east"),"the side doorway opens, then closes again: "..table.concat(heard,", "))
    check(has(heard,"door west"),"the closed door sounds as a door")
    check(count(heard,"wall north")==1,"the end wall sounds once, not on every step")
    local back=run(radar,corridor,6,2,6,14,100)
    check(not has(back,"open north"),"backing away from the end wall is not an opening (D2R's Frontier)")
    local again=run(radar,corridor,6,14,6,2,200)
    check(has(again,"wall north"),"walking at the same wall again warns again")
    check(#run(R.new(band),corridor,6,10,6,10)==0,"standing still in the corridor is silent")
end
do
    -- The map still fogged from 5 m east: the doorway east opens into unexplored ground.
    local function opened(explored)
        local g=setmetatable({explored=explored},{__index=corridor})
        local _,all=run(R.new(band),g,6,15,6,2)
        for _,e in ipairs(all) do if e.kind=="open" and e.dir=="east" then return e end end
    end
    local fogged=opened(function(x) return x<5 end)
    check(fogged and fogged.unexplored,"an opening towards fog is marked unexplored")
    local seen=opened(function() return true end)
    check(seen and not seen.unexplored,"an opening into explored ground is not")
    check(not opened(nil).unexplored,"without fog data no opening is marked")
end
do
    -- The character climbs and drops a ledge up to its climb height (2.1 m): no edge, no wall.
    -- Deeper down is an edge with no way back up, deeper than 4 m a fall that hurts, and
    -- higher up a wall.
    local function ahead(ch)
        local row="........"..string.rep(ch,8)
        return run(R.new(band),drawn({row,row,row,row,row}),1,3,7,3)
    end
    local function said(list) return table.concat(list,", ") end
    local down,up=ahead("v"),ahead("^")
    check(not has(down,"edge east") and not has(down,"wall east"),"a metre drop ahead is walked down: "..said(down))
    check(not has(up,"wall east"),"a 1.5 m ledge up is climbed: "..said(up))
    check(has(ahead("u"),"edge east"),"a 3 m drop ahead sounds as an edge")
    check(has(ahead("x"),"fall east"),"a 5 m drop ahead sounds as a fall")
    check(has(ahead("H"),"wall east"),"a 3 m rise ahead is a wall")
    local low=R.new({probeShape="band",climbHeight=0.6})
    local row="........vvvvvvvv"
    check(has(run(low,drawn({row,row,row,row,row}),1,3,7,3),"edge east"),"a character that climbs only 0.6 m hears the metre drop as an edge")
end
do
    -- A half-metre slit is no opening; a one-metre doorway is (D2R: a band and a body).
    local walls=drawn({"##############","###...########","###...########","###...........","###...........",
        "###...########","###...########","###...########","###...........","###...########",
        "###...########","###...########","###...########"})
    check(count(run(R.new(band),walls,5,13,5,2),"open east")==1,"only the doorway sounds open, not the slit")
end
do
    local fire={"####.....####","####.....####","####FFFFF####","####FFFFF####"}
    for _=1,14 do fire[#fire+1]="####.....####" end
    local g=drawn(fire)
    check(has(run(R.new(band),g,7,18,7,6),"hazard north"),"a band of fire ahead sounds as a hazard")
    local radar=R.new(band); radar.poll(g,nil,g.at(7,10),0,0)
    check(radar.state[1].confirmed=="hazard","fire 3.25 m ahead is a hazard at once, never open")
end
do
    local hall={}
    for r=1,15 do hall[r]=(r>=5 and r<=9) and "..........##........" or "...................." end
    local g=drawn(hall)
    local p=g.at(11,5)
    check(R.smallObstacle(g,p[1],p[3],0,R.config()),"a lone 1 m pillar is a small obstacle")
    local heard=run(R.new(band),g,9,12,9,1)
    check(has(heard,"small east") and not has(heard,"wall east"),"passing it sounds the small-obstacle cue: "..table.concat(heard,", "))
end
do
    -- The cone (grimdark's simulated walk): a wall ahead with the way on 1 m to the side is
    -- slid round; a dead end stays a wall; open floor asks the pathfinder nothing.
    local jog={"####.....#####","####.....#####","####.....#####","####.....#####","####.....#####","####.....#####",
        "####.....#####","####.....#####","#######..#####","####.....#####","####.....#####","####.....#####"}
    local g=drawn(jog); local cfg=R.config(); local nav=R.gridNav(g,cfg)
    local p=g.at(6,11); local north=R.directions(0)[1]
    local lane,walk=R.probe(g,p,north,cfg),R.walk(nav,g,p,north,cfg)
    check(lane.reach<=cfg.blockedAt and walk.reach>=cfg.openAt,string.format("the cone slides round a jog the lane calls a wall (%.1f, %.1f m)",lane.reach,walk.reach))
    local radar=R.new(); radar.poll(g,nav,p,0,0)
    check(radar.state[1].confirmed=="open","the radar reads the jog as open")
    local long={}; for k=1,16 do long[k]="####....####" end
    local lg=drawn(long); local straight=R.walk(R.gridNav(lg,cfg),lg,lg.at(6,16),north,cfg)
    check(straight.reach>=cfg.openAt and straight.routes==0,"a straight open way costs no route")
    local fireHall={}
    for r=1,12 do fireHall[r]=(r==6 or r==7) and ".......FF......." or "................" end
    local fg=drawn(fireHall); local fire=R.new(); fire.poll(fg,R.gridNav(fg,cfg),fg.at(8,10),0,0)
    check(fire.state[1].confirmed=="hazard","with the cone, fire ahead still reads as fire")
    -- Running at an end wall with the time spent by any route: the wall ahead still warns a
    -- metre before it, since the way there is straight and costs no route.
    local dead={"##########"}; for k=2,18 do dead[k]="####....##" end
    local dg=drawn(dead); local dnav=R.gridNav(dg,cfg); local spent=false; local path=dnav.path
    dnav.path=function(...) spent=true; return path(...) end
    dnav.exhausted=function() return spent end
    local runner,face,at=R.new(),dg.at(6,1)[3]-0.25
    for k=0,60 do
        spent=false
        local p0=dg.at(6,18); local z=p0[3]+k*0.26
        if z>face-0.3 then break end
        for _,e in ipairs(runner.poll(dg,dnav,{p0[1],0,z},0,k*0.075)) do if e.kind=="wall" and e.index==1 and not at then at=face-z end end
    end
    check(at and at>=1.0,"a wall straight ahead warns at least a metre before it")
end
do
    -- The listener's frame: facing east, ahead is east and the corridor's side walls are behind
    -- and ahead. Turning starts over silently, as a jump of the cursor does.
    local radar=R.new(band)
    radar.poll(corridor,nil,corridor.at(6,15),0,0)
    local turned=radar.poll(corridor,nil,corridor.at(6,15),90,0.05)
    local silent=true; for _,e in ipairs(turned) do if e.kind~="first" then silent=false end end
    local S=radar.state
    check(silent and S[1].dir.dx>0.99 and S[1].confirmed=="wall" and S[4].confirmed=="open","turning to face east takes the new frame silently: "..radar.describe())
    local jumped=radar.poll(corridor,nil,corridor.at(6,2),90,0.1)
    silent=true; for _,e in ipairs(jumped) do if e.kind~="first" then silent=false end end
    check(silent,"a jump of the cursor is taken silently")
    check(radar.lastReset and radar.lastReset.why=="jump" and radar.lastReset.by>3,"the start-over keeps its reason for the log")
    radar.poll(corridor,nil,corridor.at(6,2),90,0.15)
    check(radar.lastReset==nil or radar.lastReset.why=="jump","a poll that does not start over adds no reason")
end
do
    -- The radar's log of the walk: each sample says where the stick pushed and where the
    -- character went, and whether that was a free walk, a slide or a push that went nowhere.
    local clock,lines,stick=0,{},{0,-1,true}
    local host={time=function() return clock end,audioActive=function() end,stopAudio=function() end,loop=function() end,
        cue=function() return true end,radar=function() return {} end,radarReset=function() end,trace=function() return nil end,
        stick=function() return stick[1],stick[2],stick[3] end,radarLog=function(line) lines[#lines+1]=line end}
    local a=Audio.new(host)
    local actor={position={0,0,0}}
    local state={enabled=true,overlay="continuous",config={walls="changes",sonar="off",slope=false,volume=0.6,wallRange=4.572,sonarRange=12},
        cursor={0,0,0},facing=90,held={},items={},actor=actor}
    local function walk(dx,dz)
        for _=1,26 do clock=clock+0.02; actor.position={actor.position[1]+dx/13,0,actor.position[3]+dz/13}; a.tick(state,clock,true) end
        return lines[#lines]
    end
    walk(0.5,0)
    local free=walk(0.5,0)
    check(free:find("push 90",1,true) and free:find(": free$"),"the stick pushed up, facing east, walks east: "..free)
    local slide=walk(0.25,0.25)
    check(slide:find(": slide$") and slide:find("45 off the push",1,true),"going north-east against an east push is a slide: "..slide)
    local stuck=walk(0,0)
    check(stuck:find(": stuck$"),"a push that goes nowhere is stuck: "..stuck)
    stick={0,0,false}; local n=#lines
    walk(0,0)
    check(#lines==n,"standing with the stick let go writes nothing")
end
do
    -- The sound: "changes" polls the host's radar at the cursor and plays each verdict panned
    -- as its direction's wall tone; walls as bursts of that tone, openings as the whistle of
    -- their direction or the exit earcon into fog, others as cues.
    local clock,loops,cues,asked,resets=0,{},{},0,0
    local scripted={{kind="wall",index=3,dir="east",reading={reach=1}},{kind="door",index=4,dir="west",reading={reach=1.5}},
        {kind="open",index=2,dir="south",reading={reach=4}},{kind="open",index=1,dir="north",reading={reach=4},unexplored=true}}
    local host={time=function() return clock end,audioActive=function() end,stopAudio=function() end,
        loop=function(slot,name,gain,pan,pitch) loops[slot]={name=name,gain=gain,pan=pan,pitch=pitch} end,
        cue=function(name,gain,pan,pitch) cues[#cues+1]={name=name,gain=gain,pan=pan,pitch=pitch} end,
        radar=function(point,facing) asked=asked+1; local e=scripted; scripted={}; return e end,
        radarReset=function() resets=resets+1 end,trace=function() return nil end}
    local a=Audio.new(host)
    local state={enabled=true,overlay="continuous",config={walls="changes",sonar="off",slope=false,volume=0.6,wallRange=4.572,sonarRange=12},
        cursor={0,0,0},facing=0,held={},items={}}
    local function tick() clock=clock+0.02; a.tick(state,clock,false) end
    for _=1,8 do tick() end
    check(asked>=1,"changes mode asks the radar at the cursor")
    check(loops[2].gain>0 and loops[2].pan==1 and loops[2].name=="walltones/1/east","a wall to the right is a burst of the right wall tone")
    for _=1,2 do tick() end
    check(#cues==3 and cues[1].name=="door" and cues[1].pan==-1,"a door to the left is the door cue, panned left")
    check(cues[2].name=="radar/open-behind" and cues[2].pitch<1 and loops[1].gain==0,"an opening behind is the falling whistle, lowered for behind, not the wall tone")
    check(cues[3].name=="unknown" and cues[3].pan==0,"an opening ahead into fog is the sonar's unexplored sound, not the exit earcon")
    for _=1,20 do tick() end
    check(loops[2].gain==0,"the bursts are short; nothing sounds continuously")
    state.config.walls="continuous"; tick()
    check(resets==1,"leaving changes mode forgets the verdicts")
end
do
    -- A radarSounds override replaces a verdict's sound; one naming no sound keeps the default,
    -- and is reported once.
    local clock,cues,reported=0,{},{}
    local scripted={{kind="door",index=1,dir="north",reading={reach=1}},{kind="edge",index=2,dir="south",reading={reach=1}}}
    local host={time=function() return clock end,audioActive=function() end,stopAudio=function() end,loop=function() end,
        cue=function(name) cues[#cues+1]=name; return name~="no-such-sound" end,
        radar=function() local e=scripted; scripted={}; return e end,radarReset=function() end,trace=function() return nil end,
        diagnostic=function(kind,data) reported[#reported+1]=kind..":"..data.name end}
    local a=Audio.new(host)
    local state={enabled=true,overlay="continuous",config={walls="changes",sonar="off",slope=false,volume=0.6,wallRange=4.572,sonarRange=12,
        radarSounds={door="mechanism",edge="no-such-sound"}},cursor={0,0,0},facing=0,held={},items={}}
    for _=1,15 do clock=clock+0.02; a.tick(state,clock,false) end
    check(cues[1]=="mechanism","an override names the door's sound")
    check(cues[2]=="no-such-sound" and cues[3]=="radar/edge","an override naming no sound falls back to the edge's own")
    check(#reported==1 and reported[1]=="radar-sound-missing:no-such-sound","the missing sound is reported")
end
do
    -- A fall is the hazard sound: the drop hurts as fire does.
    local clock,cues=0,{}
    local scripted={{kind="fall",index=1,dir="north",reading={reach=1}}}
    local host={time=function() return clock end,audioActive=function() end,stopAudio=function() end,loop=function() end,
        cue=function(name) cues[#cues+1]=name; return true end,
        radar=function() local e=scripted; scripted={}; return e end,radarReset=function() end,trace=function() return nil end}
    local a=Audio.new(host)
    local state={enabled=true,overlay="continuous",config={walls="changes",sonar="off",slope=false,volume=0.6,wallRange=4.572,sonarRange=12},
        cursor={0,0,0},facing=0,held={},items={}}
    for _=1,10 do clock=clock+0.02; a.tick(state,clock,false) end
    check(cues[1]=="hazard-zone","a fall ahead plays the hazard sound")
end
do
    -- The poll's time spent after its first walk: the walks that needed a route wait, keep
    -- their last reading, and go first in the next poll, in the order they waited.
    local room={}
    for r=1,21 do room[r]=string.rep(".",21) end
    local function put(c,r) room[r]=room[r]:sub(1,c-1).."#"..room[r]:sub(c+1) end
    put(11,9); put(11,13); put(9,11); put(13,11)
    local g=drawn(room); local nav=R.gridNav(g,R.new().config)
    nav.exhausted=function() return true end
    local radar=R.new()
    radar.poll(g,nav,g.at(11,11),0,0)
    local waited={}; for _,i in ipairs(radar.state.carry) do waited[#waited+1]=i end
    check(#waited==3,"after the first walk a spent budget leaves the other three waiting: "..#waited)
    for _,i in ipairs(waited) do check(radar.state.skipped[i]=="budget","a waiting direction says why") end
    radar.poll(g,nav,g.at(11,11),0,0.05)
    check(radar.state.skipped[waited[1]]==nil and #radar.state.carry==2 and radar.state.carry[1]==waited[2],
        "the next poll reads the first that waited, and the others keep their turn")
end
do
    -- Stopped (the layer off, a menu, a screen), the radar starts over and comes back.
    local clock,asked,resets=0,0,0
    local host={time=function() return clock end,audioActive=function() end,stopAudio=function() end,loop=function() end,
        cue=function() return true end,radar=function() asked=asked+1; return {} end,
        radarReset=function() resets=resets+1 end,trace=function() return nil end}
    local a=Audio.new(host)
    local state={enabled=true,overlay="continuous",config={walls="changes",sonar="off",slope=false,volume=0.6,wallRange=4.572,sonarRange=12},
        cursor={0,0,0},facing=0,held={},items={}}
    local function tick() clock=clock+0.02; a.tick(state,clock,false) end
    for _=1,5 do tick() end
    local before=asked
    a.stop()
    check(resets==1,"stopping forgets the radar's verdicts")
    for _=1,5 do tick() end
    check(before>0 and asked>before,"after a stop the radar polls again")
end
do
    -- The height tone: one "up" or "down" per HighGroundThreshold climbed or dropped, nothing
    -- on uneven floor, and a cursor set down somewhere new starts the count over.
    local clock,cues=0,{}
    local host={time=function() return clock end,audioActive=function() end,stopAudio=function() end,loop=function() end,
        cue=function(name) cues[#cues+1]=name; return true end,trace=function() return nil end,
        extraData=function(key,fallback) return key=="HighGroundThreshold" and 2.3 or fallback end}
    local a=Audio.new(host)
    local state={enabled=true,overlay="continuous",config={walls="off",sonar="off",slope=true,volume=0.6,wallRange=4.572,sonarRange=12},
        cursor={0,0,0},facing=0,held={},items={}}
    local function at(y) clock=clock+0.02; state.cursor={state.cursor[1]+0.1,y,0}; a.tick(state,clock,true) end
    for k=1,40 do at(k%2==0 and 0.05 or -0.05) end
    check(#cues==0,"walking over uneven floor plays no height tone")
    for k=1,20 do at(k*0.1) end
    check(#cues==0,"two metres up is not yet high ground")
    at(2.35)
    check(#cues==1 and cues[1]=="up","2.3 metres up plays one up")
    for k=1,10 do at(2.35+k*0.01) end
    check(#cues==1,"the count starts again from the beep")
    at(0)
    check(#cues==2 and cues[2]=="down","2.3 metres down again plays one down")
    a.lastHeight=nil; at(10)
    check(#cues==2,"a cursor set down somewhere new starts over silently")
    state.config.slope=false; at(13)
    check(#cues==2,"with the tone off nothing plays")
end
print("world-radar: "..checks.." checks passed")
