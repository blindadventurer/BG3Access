-- The jump finder (a11y-world-jumps) on a made-up map: a ledge, a gap, and the far side where
-- the target stands.
local root=assert(arg[1])
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local J=assert(loadfile(root.."/lua/a11y-world-jumps.lua"))()
-- Ground x in [-10,10], z in [-10,10]: the near side z<=3, a gap 3<z<7, the far side z>=7 up
-- to 0.5 m higher. A wall at x>8 on the near side.
local function map(gapTo,farY)
    local grid={}
    function grid.heights(x,z)
        if math.abs(x)>10 or z<-10 or z>30 then return nil end
        if z>3 and z<gapTo then return nil end
        return {z>=gapTo and farY or 0}
    end
    function grid.blocked(x,y,z) return x>8 and z<=3 end
    return grid
end
local asked={}
local nav={}
function nav.from(p,goal) asked[#asked+1]=p; return p[3]>=7 and {reached=true,cost=1} or nil end
function nav.to(p) return p[3]<=3 and {reached=true,cost=math.abs(p[3])} or nil end
local from,goal={0,0,0},{0,0,20}
local jump,count=J.find(map(7,0.5),nav,from,goal)
check(jump and count>0,"a gap between the character and the target is found")
check(jump.takeoff[3]<=3 and jump.landing[3]>=7 and jump.gap>=4 and jump.gap<=6,
    "the jump leaves the near edge and lands on the far side: "..tostring(jump.gap))
check(math.abs(jump.landing[2]-0.5)<0.01 and jump.after.reached and jump.walk.reached,"its landing is on the far ground, both routes the game's")
check(math.abs(jump.takeoff[1])<=1.5,"the straightest jump toward the target is taken first: x "..tostring(jump.takeoff[1]))
-- Too far: a gap of 8 m is no jump.
check(J.find(map(12,0),nav,from,goal)==nil,"a gap wider than the jump is not offered")
-- Too high: the far side 2 m up.
check(J.find(map(7,2),nav,from,goal)==nil,"a far side higher than the jump's ceiling is not offered")
-- A drop is fine, a long fall is not.
check(J.find(map(7,-3),nav,from,goal)~=nil,"a jump down a few metres is offered")
check(J.find(map(7,-6),nav,from,goal)==nil,"a fall longer than the drop limit is not offered")
-- No route on from the landing: nothing.
local blind={from=function() return nil end,to=nav.to}
check(J.find(map(7,0),blind,from,goal)==nil,"a landing the game routes nowhere from is no way")
-- The target behind the character: no jump away from it.
asked={}
check(J.find(map(7,0),nav,from,{0,0,-9})==nil,"a jump that leads away from the target is not tried")
-- A wall is not a gap: ground on both sides with a blocked band between.
local wall={heights=function(x,z) return {0} end,blocked=function(x,y,z) return z>3 and z<5 end}
local anywhere={from=function() return {reached=true} end,to=function() return {reached=true} end}
check(J.find(wall,anywhere,from,goal)==nil,"a wall between is not a gap to jump")
print("World jumps: "..checks.." jump finder checks passed")
