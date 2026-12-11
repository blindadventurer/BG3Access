local root=assert(arg[1]); local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local Field=module("a11y-world-field")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local COMPASS={"north","northeast","east","southeast","south","southwest","west","northwest"}
local PLURAL={enemy="enemies",ally="allies",neutral="neutrals",group="more groups"}
local words={T=function(_,fallback) return fallback end,F=function(_,fallback,...) return string.format(fallback,...) end,
    plural=function(count,_,word) return count.." "..(count==1 and (word=="group" and "more group" or word) or PLURAL[word]) end,
    compass=function(yaw) return COMPASS[math.floor((yaw+22.5)/45)%8+1] end,
    length=function(m) return string.format("%.1f m",m) end,downed="Downed"}
local function unit(name,side,x,y,z,extra)
    local u={name=name,side=side,position={x,y,z}}
    for k,v in pairs(extra or {}) do u[k]=v end
    return u
end
local me=unit("Tav","allies",0,0,0,{actor=true})
local function line(units,from) return Field.line(Field.read(units,from or {0,0,0},{0,0,0}),words) end

-- Chains: within the gap of any member, and not across a ledge.
local groups=Field.chain({unit("a","enemies",0,0,0),unit("b","enemies",8,0,0),unit("c","enemies",16,0,0),unit("d","enemies",40,0,0)})
check(#groups==2 and #groups[1]==3,"a chain follows members 8 m apart and stops at a gap of 24 m")
groups=Field.chain({unit("a","enemies",0,0,0),unit("b","enemies",4,3,0)})
check(#groups==2,"a creature 3 m up on a ledge is a group of its own")
check(Field.names({unit("Goblin"),unit("Worg"),unit("Goblin")})=="2 Goblin, Worg","the same name counted, most first, one of a name alone")

-- The whole line: counts, the party from the character, groups nearest first.
local P={party=true}
local field={me,unit("Lae'zel","allies",1,0,1,P),unit("Gale","allies",2,0,0,P),unit("Astarion","allies",0,0,30,P),
    unit("Spider","enemies",-25,4,0),unit("Goblin","enemies",0,0,8),unit("Goblin","enemies",1,0,8)}
local said=line(field)
check(said=="3 enemies, 4 allies. Party together, except Astarion far north. 2 Goblin close north. Spider far west, above",
    "U: "..said)
-- Between close and far there is no distance word.
said=line({me,unit("Imp","enemies",12,0,0)})
check(said=="1 enemy, 1 ally. Imp east","no word in the middle band: "..said)
check(line({me})=="Nobody around","the character alone is nobody around")

-- A group spread over more than a quarter turn is said from end to end; all round, around.
said=line({me,unit("Zombie","enemies",0,0,12),unit("Zombie","enemies",6,0,10),unit("Zombie","enemies",10,0,6),
    unit("Zombie","enemies",12,0,0),unit("Zombie","enemies",12,0,-3)})
check(said=="5 enemies, 1 ally. 5 Zombie north to east","a spread group: "..said)
said=line({me,unit("Wolf","enemies",5,0,0),unit("Wolf","enemies",0,0,5),unit("Wolf","enemies",-5,0,0),unit("Wolf","enemies",0,0,-5)})
check(said=="4 enemies, 1 ally. 4 Wolf close around","a ring: "..said)

-- The party apart from the character, a downed member named so.
said=line({me,unit("Lae'zel","allies",0,0,20,P),unit("Gale","allies",1,0,21,{downed=true,party=true})})
check(said=="3 allies. Party apart: Lae'zel, Gale Downed far north","party apart: "..said)

-- Three groups said, the rest counted; enemies before neutrals.
local many={me}
for i=1,4 do many[#many+1]=unit("Bandit","enemies",i*30,0,0) end
many[#many+1]=unit("Farmer","neutrals",0,0,-5)
said=line(many)
check(said=="4 enemies, 1 ally, 1 neutral. Bandit far east. Bandit far east. Bandit far east, and 2 more groups",
    "beyond three: "..said)

-- Places are said from the point handed in; the party still from the character.
said=Field.line(Field.read({me,unit("Lae'zel","allies",1,0,0,P),unit("Imp","enemies",0,0,4)},{0,0,10},{0,0,0}),words,"From the cursor")
check(said=="From the cursor: 1 enemy, 2 allies. Party together. Imp close south","from the cursor: "..said)

-- Shift+U's rows: counts, the party, each group in metres with its members and its ping.
local rows=Field.rows(Field.read(field,{0,0,0},{0,0,0}),words)
check(#rows==4,"counts, party and two groups: "..#rows)
check(rows[1].text=="3 enemies, 4 allies" and rows[1].members==nil,"the first row is the counts")
check(rows[2].text=="Party together, except Astarion, 30.0 m north" and #rows[2].members==4 and rows[2].party,"the party row: "..rows[2].text)
check(rows[3].text=="2 Goblin, 8.0 m north, 1.0 m across" and #rows[3].members==2 and rows[3].ping~=nil,"a group row: "..rows[3].text)
check(rows[4].text=="Spider, 25.0 m west, above","a lone creature's row: "..rows[4].text)

-- An ally outside the party (a friendly stranger, a summons) is a group of its own, after the
-- enemies; only the party is judged together or apart.
said=line({me,unit("Lae'zel","allies",1,0,0,P),unit("Zevlor","allies",0,0,30),unit("Imp","enemies",0,0,4)})
check(said=="1 enemy, 3 allies. Party together. Imp close north. Zevlor far north","a friendly stranger: "..said)
-- The cursor resting on one goblin of two: the other's direction, not "around".
said=line({me,unit("Goblin","enemies",0,0,8),unit("Goblin","enemies",0,0,13)},{0,0,8})
check(said=="2 enemies, 1 ally. 2 Goblin close north","a group the cursor rests on: "..said)
print(string.format("world-field: %d checks passed",checks))
