-- Change-only wall radar: the "changes" mode of the wall tones.
-- The four wall-tone directions (ahead, behind, right and left of the navigation listener)
-- each answer one question about the point the radar follows (the exploration cursor):
-- can a body walk on this way, and what stops it? A short sound plays only when that
-- answer flips and the flip has held for a little travel. Gliding down a corridor or
-- standing still is silent; a side opening, a wall ahead, a door, an edge, a fall or fire sounds once.
-- The rules are Diablo II Resurrected Access's radar (D2R, src/radar.cpp: Observe, Deliver,
-- Frontier, the way back, small obstacles from src/radar_structure.cpp), the reach is the
-- simulated walk of grimdark's walk_sim (src/world.cpp), and the numbers were tuned by ear
-- over seven walks of a workspace prototype in the Nautiloid (November 2026).
-- Game queries are injected, as in a11y-world-frontier.lua and a11y-world-rooms.lua:
--   grid.heights(x,z)  -> floor heights in that column, or nil
--   grid.flags(x,y,z)  -> set of tile flag names {WalkBlock=true,...}, or nil when there is no
--                         tile; Danger=true marks a surface the layer reports as a hazard
--   nav.path(from,to)  -> route points {{x,y,z},...} from near `from` towards `to`, or nil
--   nav.exhausted()    -> optional: true once this poll's pathfinding time is spent
--   grid.explored(x,z) -> optional: false where the game's map is still fogged
local M={}
M.defaults={
    cell=0.5,           -- AI grid tile, metres
    laneHalf=1,         -- tiles either side of the line: a lane 1.5 m wide (D2R 1 cell)
    bodyTiles=1,        -- the body that must fit through, in tiles (the player's Move bound is 0.25 m)
    smallSpan=5,        -- a blocked patch at most this many tiles across, standing alone, is a
                        -- small obstacle: a pillar or crate to step round (D2R: one map tile, 5 cells)
    smallFloor=1.5,     -- small-obstacle test: floor within this of the walker's is the same level
    smallObstacles="click", -- "click": its own cue; "ignore": walked round silently; "off": a wall
    maxReach=4.0,       -- look no further, metres
    blockedAt=2.0,      -- reach at or under this: blocked
    openAt=3.0,         -- reach at or over this: open; in between, the last verdict stands
    hazardAt=4.0,       -- a hazard nearer than this along the way: never open. Fire warned only
                        -- at 1.3 m and 0.7 m with the wall distance, and the player died in it
    climbHeight=2.1,    -- a ledge up to this, up or down, is walked: the game climbs and drops it
                        -- (the host's climb height for the steered character). Higher up is a
                        -- wall, deeper down an edge: no way back up. Until 2026-12-09 a rise over
                        -- the step height (0.6 m) was a wall and a drop over 0.6 m an edge,
                        -- though both walks crossed them
    fallHeight=4.0,     -- a drop deeper than this hurts: a fall (FallDamageMinimumDistance)
    confirmTravel=1.0,  -- an opening must hold for this much travel: the narrowest real passage
                        -- on the logged Nautiloid floor; shorter notches were 22% of open stretches
    confirmWall=0.5,    -- a wall, door, edge or hazard after this much (D2R and PoE2 confirm a
                        -- blocker within 60 to 75 ms of walking; 1 m warned too late)
    stillTravel=0.1,    -- moved less than this between polls: standing ...
    stoppedAfter=0.2,   -- ... for this many seconds (D2R stoppedMs) ...
    confirmStill=0.1,   -- ... then a flip holds after this many seconds (D2R: two polls)
    openingGap=0.5,     -- at most one opening per direction this often; blockers never wait (D2R)
    frontierPast=0.75,  -- backing off a remembered wall: an opening must reach this far past it
    frontierSide=10.0,  -- the wall is remembered while the walker stays this close sideways
    resetJump=3.0,      -- moved further than this between polls: start over, silently
    resetTurn=1.0,      -- the listener turned by more than this many degrees: start over
    unexploredPast=6.0, -- an opening is unexplored when fog lies on its line within this many
                        -- metres past the reach; the reach stops at maxReach, fog is often further
    probeShape="cone",  -- "cone": the simulated walk; "band": the straight body-wide lane only
    walkLook=1.25,      -- cone: each step asks for the point this far ahead (grimdark 1.25)
    walkStep=0.25,      -- cone: and moves this far along the route (grimdark 0.25)
    walkRoutes=30,      -- cone: routes one walk may ask for (about 1.1 ms each in BG3)
    walkReuse=1.0,      -- cone: standing, a direction's walk is reused this many seconds; the same
                        -- slide walked every poll was 74 of 185 slow polls on the seventh walk
    coneHalf=1.5,       -- cone: half-width at the feet, metres (grimdark 1.5)
    coneDeg=20,         -- cone: widening per side, degrees (grimdark 20)
}
-- Flags that stop a body. WalkBlockCharacter is left out: characters move, and the walker
-- blocks its own tile. Blocker is left out because no read ever shows it: GetHeightsAt and the
-- tile reads skip a Blocker tile (SE GameDefinitions/Ai.inl, ToTilePos and GetHeightsAt), so
-- such a tile has no floor here, "void" for a step and "blocked" for a small obstacle.
M.BLOCK={"WalkBlock","WalkBlock2","WalkBlockItem","StaticBlock","GenericBlock"}
M.DOOR={"DoorItemBlock"}
-- Cues of one poll sound most urgent first.
M.URGENCY={hazard=1,fall=1,edge=2,wall=3,small=3,door=4,open=6}
local STOP_RANK={hazard=0,fall=1,edge=2,door=3,wall=4,void=4}
function M.config(options)
    local c={}
    for k,v in pairs(M.defaults) do c[k]=v end
    for k,v in pairs(options or {}) do if M.defaults[k]~=nil and type(v)==type(M.defaults[k]) then c[k]=v end end
    return c
end
-- The wall tones' four directions, in their slot order: ahead, behind, right, left of the
-- listener facing (degrees clockwise from north, +z; east is +x).
function M.directions(facing)
    local r=facing*math.pi/180; local s,c=math.sin(r),math.cos(r)
    return {{dx=s,dz=c,name="north"},{dx=-s,dz=-c,name="south"},{dx=c,dz=-s,name="east"},{dx=-c,dz=s,name="west"}}
end
function M.tileCentre(v,cell) return math.floor(v/cell)*cell+cell/2 end
local function nearest(heights,y)
    local best,bd
    for _,h in ipairs(heights or {}) do local d=math.abs(h-y); if not bd or d<bd then best,bd=h,d end end
    return best,bd
end
-- What a tile's flags say: "hazard", "door", "wall", or nil for floor.
function M.tileKind(f)
    if f.Danger then return "hazard" end
    for _,name in ipairs(M.DOOR) do if f[name] then return "door" end end
    for _,name in ipairs(M.BLOCK) do if f[name] then return "wall" end end
end
local function flagsAt(grid,x,z,y,cell)
    local tx,tz=M.tileCentre(x,cell),M.tileCentre(z,cell)
    local h=nearest(grid.heights(tx,tz),y)
    return h and grid.flags(tx,h,tz)
end
-- Can a body step from height y onto the tile at (x,z)? The new height, or nil and why:
-- "hazard", "wall" (a blocking flag or a rise over climbHeight), "door", "edge" (a drop over
-- climbHeight), "fall" (a drop over fallHeight) or "void" (no floor).
function M.stepOnto(grid,x,z,y,cfg)
    local h,d=nearest(grid.heights(x,z),y)
    if not h then return nil,"void" end
    if d>cfg.climbHeight+0.02 then
        if h<y-cfg.fallHeight then return nil,"fall",h end
        if h<y then return nil,"edge",h end
        return nil,"wall",h
    end
    local f=grid.flags(x,h,z)
    if not f then return nil,"void" end
    local kind=M.tileKind(f)
    if kind then return nil,kind,h end
    return h
end
-- D2R's small obstacle: the 8-connected blocked patch at the hit is at most smallSpan tiles
-- across, every tile of it flagged blocking (a tile with no floor counts too: a pillar's core),
-- and a ring of floor one body reach plus a tile wide stands round it. By flags, not height:
-- the Nautiloid's floor rolls more than a step within 2 m of a pillar.
local function tileClass(grid,x,z,y,cfg)
    local h,d=nearest(grid.heights(x,z),y)
    if not h then return "blocked" end
    if d>cfg.smallFloor then return "other" end
    local f=grid.flags(x,h,z)
    if not f then return "other" end
    local kind=M.tileKind(f)
    return kind=="wall" and "blocked" or kind and "other" or "open"
end
function M.smallObstacle(grid,x,z,y,cfg)
    local cell=cfg.cell
    if tileClass(grid,x,z,y,cfg)~="blocked" then return false end
    local seen,list,i={["0,0"]=true},{{0,0}},1
    local left,right,bottom,top=0,0,0,0
    while i<=#list do
        local ci,cj=list[i][1],list[i][2]; i=i+1
        left,right,bottom,top=math.min(left,ci),math.max(right,ci),math.min(bottom,cj),math.max(top,cj)
        if right-left+1>cfg.smallSpan or top-bottom+1>cfg.smallSpan then return false end
        for dj=-1,1 do for di=-1,1 do
            local ni,nj=ci+di,cj+dj; local key=ni..","..nj
            if not seen[key] then
                seen[key]=true
                local class=tileClass(grid,x+ni*cell,z+nj*cell,y,cfg)
                if class=="other" then return false end
                if class=="blocked" then list[#list+1]={ni,nj} end
            end
        end end
    end
    local margin=math.floor(math.max(1,math.floor(cfg.bodyTiles+0.5))/2)+1
    for nj=bottom-margin,top+margin do for ni=left-margin,right+margin do
        if (ni<left or ni>right or nj<bottom or nj>top)
            and tileClass(grid,x+ni*cell,z+nj*cell,y,cfg)~="open" then return false end
    end end
    return true
end
-- How far a BODY gets along a lane (D2R: a band and a body, not a ray). A flood moves the
-- body forward or sideways inside the lane, never back, so a lane that bends round a pillar
-- is open and a gap narrower than the body is not. Returns {reach, stop, hx, hz, small,
-- along, side, fireOnLine}; stop is nil when the lane ran out of range.
function M.probe(grid,p,dir,cfg)
    local cell,px,py,pz=cfg.cell,p[1],p[2],p[3]
    local ox,oz=M.tileCentre(px,cell),M.tileCentre(pz,cell)
    local dx,dz=dir.dx,dir.dz; local sx,sz=dz,-dx
    local along,side=px*dx+pz*dz,px*sx+pz*sz
    local originAlong=ox*dx+oz*dz
    local maxF=math.ceil((cfg.maxReach+along-originAlong)/cell)
    local L,w=cfg.laneHalf,math.max(1,math.floor(cfg.bodyTiles+0.5))
    local lo,hi=-L,L-w+1
    if hi<lo then lo=-math.floor((w-1)/2); hi=lo end
    local function tileAt(f,t) return ox+f*cell*dx+t*cell*sx,oz+f*cell*dz+t*cell*sz end
    local smallMemo={}
    local function ignorable(x,z)
        if cfg.smallObstacles~="ignore" then return false end
        local key=x..","..z
        if smallMemo[key]==nil then smallMemo[key]=M.smallObstacle(grid,x,z,py,cfg) end
        return smallMemo[key]
    end
    local function fits(f,s,y)
        local h,hd,why,rank,bx,bz
        for t=s,s+w-1 do
            local x,z=tileAt(f,t)
            local th,twhy=M.stepOnto(grid,x,z,y,cfg)
            if not th and (twhy=="wall" or twhy=="void") and ignorable(x,z) then th,twhy=y,nil end
            if th then if not hd or math.abs(t)<hd then h,hd=th,math.abs(t) end
            else
                local r=STOP_RANK[twhy] or 9
                if not rank or r<rank then why,rank,bx,bz=twhy,r,x,z end
            end
        end
        if why then return nil,why,bx,bz end
        return h
    end
    local seen,queue={},{}
    for s=lo,hi do local h=fits(0,s,py); if h then seen["0,"..s]=h; queue[#queue+1]={0,s,h} end end
    if #queue==0 then
        -- The walker stands where no body-wide spot fits: start nearest the line.
        local s=math.max(lo,math.min(hi,-math.floor((w-1)/2))); seen["0,"..s]=py; queue[1]={0,s,py}
    end
    local head,farF,stops=1,0,{}
    while head<=#queue do
        local f,s,y=queue[head][1],queue[head][2],queue[head][3]; head=head+1
        if f>farF then farF=f end
        for _,n in ipairs({{f+1,s},{f,s-1},{f,s+1}}) do
            local nf,ns=n[1],n[2]; local key=nf..","..ns
            if nf<=maxF and ns>=lo and ns<=hi and seen[key]==nil then
                local h,why,bx,bz=fits(nf,ns,y)
                if h then seen[key]=h; queue[#queue+1]={nf,ns,h}
                elseif nf>f then
                    seen[key]=false
                    -- A hazard, fall, edge or door anywhere across the row outranks a wall; else nearest the line.
                    local st=stops[nf]; local rank=STOP_RANK[why] or 9
                    local srank=st and (STOP_RANK[st.reason] or 9)
                    if not st or rank<srank or rank==srank and math.abs(ns)<math.abs(st.s) then
                        stops[nf]={reason=why,s=ns,x=bx,z=bz}
                    end
                end
            end
        end
    end
    local reach=math.max(0,math.min(cfg.maxReach,originAlong+farF*cell+cell/2-along))
    local r={reach=reach,along=along,side=side}
    local st=farF<maxF and stops[farF+1]
    if st then
        r.stop,r.hx,r.hz=st.reason,st.x,st.z
        if (st.reason=="wall" or st.reason=="void") and cfg.smallObstacles=="click" then
            r.small=M.smallObstacle(grid,st.x,st.z,py,cfg)
        end
    end
    -- A hazard on the walker's own straight line is a hazard, whatever the lane's sideways
    -- tolerance finds beside it (a 1 m fire ahead read as open with a 0.5 m body).
    local fy=py
    for f=1,maxF do
        local x,z=tileAt(f,0)
        local h,why=M.stepOnto(grid,x,z,fy,cfg)
        if why=="hazard" then
            local d=math.max(0,originAlong+f*cell-cell/2-along)
            if d<cfg.hazardAt then r.stop,r.reach,r.small,r.hx,r.hz,r.fireOnLine="hazard",d,nil,x,z,true end
            break
        end
        if not h then break end
        fy=h
    end
    return r
end
-- The goal of a walk step, moved onto the nearest walkable tile (Grim Dawn's slide).
local function snapGoal(grid,x,z,y,cfg)
    local cell=cfg.cell; local cx,cz=M.tileCentre(x,cell),M.tileCentre(z,cell)
    local best,bd,by; local n=math.ceil(cfg.walkLook/cell)
    for j=-n,n do for i=-n,n do
        local tx,tz=cx+i*cell,cz+j*cell
        local h=M.stepOnto(grid,tx,tz,y,cfg)
        if h then local d=(tx-x)^2+(tz-z)^2; if not bd or d<bd then best,bd,by={tx,tz},d,h end end
    end end
    if best then return {best[1],by,best[2]} end
end
-- A straight body-wide line on the grid, every half tile a step from the last: the height
-- at its end, or nil. Hazards refuse it, so a step beside fire asks the pathfinder.
local function straightTo(grid,x,y,z,gx,gz,cfg)
    local cell=cfg.cell; local dx,dz=gx-x,gz-z
    local len=math.sqrt(dx*dx+dz*dz)
    if len<1e-6 then return y end
    local ax,az=-dz/len,dx/len
    local half=(math.max(1,math.floor(cfg.bodyTiles+0.5))-1)/2
    local n=math.max(1,math.ceil(len/(cell/2))); local cy=y
    for k=1,n do
        local lx,lz=x+dx*k/n,z+dz*k/n; local h
        for t=-half,half do
            local th=M.stepOnto(grid,M.tileCentre(lx+ax*t*cell,cell),M.tileCentre(lz+az*t*cell,cell),cy,cfg)
            if not th then return nil end
            if not h or math.abs(t)<0.51 then h=th end
        end
        cy=h
    end
    return cy
end
-- grimdark's simulated walk: "pushing this way, how far do I get?" BG3 slides along walls,
-- so a wall you slide along is not a stop. Each step asks for the point walkLook ahead, moves
-- walkStep along the first leg of the game's route there, and ends when the walk stops, turns
-- back, enters a hazard or leaves a cone coneHalf wide at the feet, widening coneDeg a side.
-- A step whose goal is reachable in a straight line asks no route (grimdark's fast path).
-- Returns {reach, stop, nearFire, routes, fast}, or nil and why it gave up ("budget",
-- "route cap") when mayStop and the poll's time is spent.
function M.walk(nav,grid,p,dir,cfg,mayStop)
    local dx,dz,cell=dir.dx,dir.dz,cfg.cell
    local tanA=math.tan(cfg.coneDeg*math.pi/180)
    local x,y,z=p[1],p[2],p[3]
    local prog,best,stall,routes,fast=0,0,0,0,0
    local stop,exitAt,nearFire="reached the end"
    for _=1,math.floor(cfg.maxReach/cfg.walkStep*6)+20 do
        local rx,rz=x+dx*cfg.walkLook,z+dz*cfg.walkLook
        local cx,cy,cz
        local sy=straightTo(grid,x,y,z,rx,rz,cfg)
        if sy then cx,cy,cz=rx,sy,rz; fast=fast+1
        else
            if routes>=cfg.walkRoutes then return nil,"route cap" end
            local goal=snapGoal(grid,rx,rz,y,cfg)
            if not goal then stop="no floor ahead"; break end
            if mayStop and nav.exhausted and nav.exhausted() then return nil,"budget" end
            routes=routes+1
            local nodes=nav.path({x,y,z},goal)
            if not nodes or #nodes==0 then stop="no route"; break end
            for _,q in ipairs(nodes) do
                if (q[1]-x)^2+(q[3]-z)^2>0.0004 then cx,cy,cz=q[1],q[2],q[3]; break end
            end
            if not cx then stop="the route ends here"; break end
        end
        local lx,lz=cx-x,cz-z; local ld=math.sqrt(lx*lx+lz*lz)
        if (lx*dx+lz*dz)/ld<0 then stop="the way turns back"; break end
        local step=math.min(cfg.walkStep,ld)
        local nx,nz=x+lx/ld*step,z+lz/ld*step; local ny=y+(cy-y)*step/ld
        local f=flagsAt(grid,nx,nz,ny,cell)
        if f and f.Danger then stop="hazard"; break end
        if not nearFire then
            for j=-1,1 do for i=-1,1 do
                local nf=flagsAt(grid,nx+i*cell,nz+j*cell,ny,cell)
                if nf and nf.Danger then nearFire=true end
            end end
        end
        x,y,z=nx,ny,nz
        local ox,oz=x-p[1],z-p[3]
        prog=ox*dx+oz*dz
        if math.abs(ox*dz-oz*dx)>cfg.coneHalf+math.max(prog,0)*tanA then exitAt=math.max(prog,0); stop="leaves the cone"; break end
        if prog>=cfg.maxReach then break end
        if prog>best+0.05 then best,stall=prog,0
        else stall=stall+1; if stall>math.floor(2/cfg.walkStep)+4 then stop="no progress"; break end end
    end
    return {reach=exitAt or math.max(0,math.min(prog,cfg.maxReach)),stop=stop,nearFire=nearFire,routes=routes,fast=fast}
end
-- A stand-in for the game's pathfinder, for the offline tests only: breadth-first over
-- walkable tiles, eight ways without cutting corners.
function M.gridNav(grid,cfg)
    local nav={calls=0}
    function nav.path(from,to)
        nav.calls=nav.calls+1
        local cell=cfg.cell
        local sx,sz=M.tileCentre(from[1],cell),M.tileCentre(from[3],cell)
        local gx,gz=M.tileCentre(to[1],cell),M.tileCentre(to[3],cell)
        local function key(x,z) return string.format("%.2f,%.2f",x,z) end
        local function ok(x,z) return M.stepOnto(grid,x,z,from[2],cfg)~=nil end
        local prev,queue,head,found={[key(sx,sz)]=false},{{sx,sz}},1,false
        while head<=#queue and head<4000 do
            local q=queue[head]; head=head+1
            if math.abs(q[1]-gx)<0.01 and math.abs(q[2]-gz)<0.01 then found=true; break end
            for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1},{1,1},{1,-1},{-1,1},{-1,-1}}) do
                local nx,nz=q[1]+d[1]*cell,q[2]+d[2]*cell; local k=key(nx,nz)
                if prev[k]==nil and ok(nx,nz) and (d[1]==0 or d[2]==0 or ok(q[1]+d[1]*cell,q[2]) and ok(q[1],q[2]+d[2]*cell)) then
                    prev[k]=key(q[1],q[2]); queue[#queue+1]={nx,nz}
                end
            end
        end
        if not found then return nil end
        local nodes,k={},key(gx,gz)
        while prev[k] do
            local x,z=k:match("^(.-),(.-)$")
            table.insert(nodes,1,{tonumber(x),from[2],tonumber(z)}); k=prev[k]
        end
        return nodes
    end
    return nav
end
-- The verdict of one reading on its own: "open", "wall", "door", "edge", "fall", "hazard", or nil
-- between the thresholds (the last verdict stands).
local function rawVerdict(r,cfg)
    if r.stop=="hazard" and r.reach<cfg.hazardAt then return "hazard" end
    if r.reach>=cfg.openAt then return "open" end
    if r.reach>cfg.blockedAt then return nil end
    if r.stop=="door" or r.stop=="edge" or r.stop=="fall" then return r.stop end
    return "wall"
end
local function blocked(v) return v~=nil and v~="open" end
-- With the cone, the reach is the walk's and the lane still names what stops it. The walk
-- may only overrule a wall or a small obstacle (you slide or are steered past those): fire
-- on the walker's line and an edge, fall or door within blockedAt stand as the lane sees them,
-- since the pathfinder routes round fire and over drops. Fire elsewhere in the lane stands
-- unless the walk passes it with a tile of clear ground beside it all the way.
local function coneReading(r,st,nav,grid,p,t,cfg,mayStop)
    if r.fireOnLine then return r end
    if (r.stop=="edge" or r.stop=="fall" or r.stop=="door") and r.reach<=cfg.blockedAt then return r end
    local last,w=st.lastWalk
    if last and t-last.t<cfg.walkReuse and math.abs(p[1]-last.x)+math.abs(p[3]-last.z)<cfg.stillTravel then w=last.walk
    else
        local why; w,why=M.walk(nav,grid,p,st.dir,cfg,mayStop)
        if not w then return nil,why end
        st.lastWalk={x=p[1],z=p[3],t=t,walk=w}
    end
    if r.stop=="hazard" and r.reach<cfg.hazardAt and (w.stop=="hazard" or w.nearFire or w.reach<cfg.openAt) then return r end
    r.bandReach,r.reach=r.reach,w.reach
    if w.stop=="hazard" then r.stop,r.small="hazard",nil
    elseif w.reach>=cfg.openAt then r.stop,r.small=nil,nil
    elseif not r.stop then r.stop="wall" end
    return r
end
function M.new(options)
    local cfg=M.config(options)
    local radar={config=cfg}
    local S
    -- Forget every verdict: the next reading is taken silently.
    function radar.reset()
        S={heading={},inPassage=false,carry={},turn=1}
        radar.state=S; radar.facing=nil; radar.anchor=nil; radar.lastReset=nil
    end
    radar.reset()
    -- Feed one direction's reading; an event when something is to be heard or logged:
    -- {kind="wall"|"small"|"door"|"edge"|"fall"|"hazard"|"open"} to sound, {kind="first"} silent,
    -- {kind="held",why=...} an opening not sounded.
    local function update(st,r,t,p)
        local raw=rawVerdict(r,cfg)
        if raw and not st.confirmed then
            st.confirmed,st.cand=raw,nil
            if raw~="open" then st.wall={along=r.along+r.reach,side=r.side} end
            return {kind="first",verdict=raw}
        end
        if not raw or raw==st.confirmed then st.cand=nil; return nil end
        if st.cand~=raw then st.cand,st.candAt,st.candX,st.candZ=raw,t,p[1],p[3]; return nil end
        local travel=math.sqrt((p[1]-st.candX)^2+(p[3]-st.candZ)^2)
        local standing=S.lastMoveAt and t-S.lastMoveAt>=cfg.stoppedAfter and t-st.candAt>=cfg.confirmStill
        if travel<(raw=="open" and cfg.confirmTravel or cfg.confirmWall) and not standing then return nil end
        if raw~="open" then
            st.confirmed,st.cand,st.wayBack=raw,nil,nil
            st.wall={along=r.along+r.reach,side=r.side}
            -- "small" only changes the sound; a wall turning into a small obstacle is no change.
            return {kind=raw=="wall" and r.small and "small" or raw}
        end
        -- D2R's Frontier: backing away from a wall is not an opening. The direction becomes
        -- open silently, so walking at the same wall again warns again.
        local w=st.wall
        if w and math.abs(r.side-w.side)<=cfg.frontierSide and r.along+r.reach<w.along+cfg.frontierPast then
            st.confirmed,st.cand="open",nil
            return {kind="held",why="backing away from the wall"}
        end
        -- D2R's way back: the doorway just walked through, taken as read once.
        if st.wayBack then
            st.confirmed,st.cand,st.wayBack,st.lastOpenAt="open",nil,nil,t
            return {kind="held",why="the way you came"}
        end
        if t-(st.lastOpenAt or -math.huge)<cfg.openingGap then return nil end
        st.confirmed,st.cand,st.lastOpenAt="open",nil,t
        return {kind="open"}
    end
    -- Travel over the last metre or so, or nil standing.
    local function heading(p)
        local H=S.heading; local last=H[#H]
        if not last or math.abs(p[1]-last.x)+math.abs(p[3]-last.z)>=0.25 then
            H[#H+1]={x=p[1],z=p[3]}; if #H>6 then table.remove(H,1) end
        end
        local dx,dz=p[1]-H[1].x,p[3]-H[1].z
        if dx*dx+dz*dz>=0.09 then return dx,dz end
    end
    -- D2R marks the direction most against the step that crossed into another room. Leaving
    -- a passage stands in for it: one axis had both sides blocked, now neither has. The mark
    -- lapses at another confirmation that way, the next passage exit, or openAt away.
    local function trackPassage(p)
        for _,st in ipairs(S) do
            if st.wayBack and math.sqrt((p[1]-st.wayBack.x)^2+(p[3]-st.wayBack.z)^2)>cfg.openAt then st.wayBack=nil end
        end
        local hx,hz=heading(p)
        local now=blocked(S[1].confirmed) and blocked(S[2].confirmed) or blocked(S[3].confirmed) and blocked(S[4].confirmed)
        local left=S.inPassage and not now
        S.inPassage=now
        if not left or not hx then return nil end
        local back,best=nil,0
        for i,st in ipairs(S) do
            st.wayBack=nil
            local along=hx*st.dir.dx+hz*st.dir.dz
            if along<best then back,best=i,along end
        end
        if back then S[back].wayBack={x=p[1],z=p[3]} end
        return back
    end
    -- Direction of travel first, so the way ahead is read before the time runs out; then those
    -- the budget left out, in the order they waited; then the rest in turn.
    local function order()
        local out,seen={},{}
        local function add(i) if not seen[i] then seen[i]=true; out[#out+1]=i end end
        local H=S.heading
        if #H>=2 then
            local dx,dz=H[#H].x-H[1].x,H[#H].z-H[1].z
            if dx*dx+dz*dz>=0.09 then
                local ahead,best
                for i,st in ipairs(S) do local a=dx*st.dir.dx+dz*st.dir.dz; if not best or a>best then ahead,best=i,a end end
                add(ahead)
            end
        end
        for _,i in ipairs(S.carry) do add(i) end
        for k=0,3 do add((S.turn-1+k)%4+1) end
        S.turn=S.turn%4+1
        return out
    end
    -- One poll at point p (the anchor) with the listener at `facing` degrees, t in seconds.
    -- Returns the events most urgent first (each with index 1..4: ahead, behind, right,
    -- left, and the reading) and the four readings. The first walk of a poll always
    -- finishes; after it, nav.exhausted() may stop a walk that needs a route, which then
    -- keeps its last reading and goes first next poll (RangeFinder's time slicing).
    function radar.poll(grid,nav,p,facing,t)
        local a=radar.anchor
        local turn=radar.facing and math.abs((facing-radar.facing+180)%360-180)
        local jump=a and math.sqrt((p[1]-a[1])^2+(p[3]-a[3])^2)
        if not radar.facing or turn>cfg.resetTurn or jump and jump>cfg.resetJump then
            -- Why it started over, for the log: every verdict is forgotten and the next is silent.
            local why=radar.facing and (turn>cfg.resetTurn and {why="turn",by=turn} or {why="jump",by=jump}) or nil
            radar.reset(); radar.facing=facing; radar.lastReset=why
        end
        radar.anchor={p[1],p[2],p[3]}
        if not S[1] then for i,dir in ipairs(M.directions(facing)) do S[i]={dir=dir} end end
        if not S.lastPos or math.abs(p[1]-S.lastPos[1])+math.abs(p[3]-S.lastPos[2])>=cfg.stillTravel then
            S.lastMoveAt,S.lastPos=t,{p[1],p[3]}
        end
        local cone=cfg.probeShape=="cone" and nav~=nil
        local readings,events,carry,skipped={},{},{},{}
        for k,i in ipairs(order()) do
            local st=S[i]
            local r,why=M.probe(grid,p,st.dir,cfg)
            if cone then r,why=coneReading(r,st,nav,grid,p,t,cfg,k>1) end
            if not r then
                skipped[i]=why
                if why=="budget" then carry[#carry+1]=i end
                readings[i]=S.readings and S.readings[i]
            else
                readings[i]=r
                local e=update(st,r,t,p)
                if e then e.index,e.dir,e.reading=i,st.dir.name,r; events[#events+1]=e end
            end
        end
        S.carry,S.readings,S.skipped=carry,readings,skipped
        -- An opening into ground the map has not shown yet is news a known one is not.
        if grid.explored then
            for _,e in ipairs(events) do
                if e.kind=="open" then
                    local dir=S[e.index].dir
                    for d=1,math.floor(e.reading.reach+cfg.unexploredPast) do
                        if grid.explored(p[1]+dir.dx*d,p[3]+dir.dz*d)==false then e.unexplored=true; break end
                    end
                end
            end
        end
        local back=trackPassage(p)
        if back then
            -- The way back usually opens in the very poll that leaves the passage, before
            -- the mark exists: that opening is the one taken as read.
            for _,e in ipairs(events) do
                if e.index==back and e.kind=="open" then e.kind,e.why="held","the way you came"; S[back].wayBack=nil end
            end
            events[#events+1]={kind="mark",index=back,dir=S[back].dir.name,reading=readings[back]}
        end
        table.sort(events,function(x,y)
            local ux,uy=M.URGENCY[x.kind] or 99,M.URGENCY[y.kind] or 99
            if ux~=uy then return ux<uy end
            return x.index<y.index
        end)
        return events,readings
    end
    -- "north open 4.0 m, south wall 1.5 m (wall), ..." for diagnostics.
    function radar.describe()
        local parts={}
        for i,st in ipairs(S) do
            local r=S.readings and S.readings[i]
            parts[#parts+1]=st.dir.name.." "..(st.confirmed or "unknown")..(r and string.format(" %.1f m",r.reach)..(r.stop and " ("..r.stop..")" or "") or "")
        end
        return table.concat(parts,", ")
    end
    return radar
end
return M
