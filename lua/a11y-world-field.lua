-- Who is around, as groups: the shape of the field rather than one creature at a time (U, and
-- Shift+U's list). Stepping through eight enemies with their pings, the first two are forgotten
-- by the eighth, and whether the third and fourth stood together is lost (the player,
-- 2026-12-10). Nothing here reads the game: the world layer hands in the scanner's people, the
-- point places are said from (the one the scanner says them from) and its own words.
--
-- Groups are chains: a creature belongs to a group when it stands within GAP of any member and
-- no more than CLIMB above or below it. A radius around a centre imposes a size and cuts or
-- merges at random; a chain follows the real shape (docs/world-navigation.md, "Who is around,
-- in groups"). GAP is a turn's walk; tried on the game's own
-- placements of the 48 fights of three or more in Act 1 and the Underdark, it left one group in
-- 15, several in 28 and everyone alone in 5 (3 m left 23 alone, 18 m merged 38 into one). CLIMB
-- is the game's high ground. All the limits are fixed numbers, not the movement left, so the
-- words do not change as a turn is spent.
local M={}
M.GAP=9
M.CLIMB=2.3
M.CLOSE=9
M.FAR=18
-- A group whose members' bearings fill more than SPAN degrees is said from one end to the other;
-- more than AROUND, it is all around. A member standing at the point places are said from has
-- no bearing and does not widen it: the cursor resting on one goblin of two leaves the other's
-- direction, not "around".
M.SPAN=90
M.AROUND=180
-- Groups U says; the rest are counted, and all of them are in Shift+U's list.
M.SHOWN=3
-- A creature nearer than this to the point places are said from has no bearing of its own.
local HERE=0.5

local function flat(a,b) return math.sqrt((a[1]-b[1])^2+(a[3]-b[3])^2) end
local function yaw(from,to) return (math.atan(to[1]-from[1],to[3]-from[3])*180/math.pi)%360 end

-- units: {position={x,y,z}, ...}. Returns the groups, each a list of units, in the units' order.
function M.chain(units,gap,climb)
    gap=gap or M.GAP; climb=climb or M.CLIMB
    local parent={}
    for i=1,#units do parent[i]=i end
    local function find(i)
        while parent[i]~=i do parent[i]=parent[parent[i]]; i=parent[i] end
        return i
    end
    for i=1,#units do
        for j=i+1,#units do
            local a,b=units[i].position,units[j].position
            if flat(a,b)<=gap and math.abs(a[2]-b[2])<=climb then parent[find(i)]=find(j) end
        end
    end
    local groups,byRoot={},{}
    for i,u in ipairs(units) do
        local root=find(i)
        local g=byRoot[root]
        if not g then g={}; byRoot[root]=g; groups[#groups+1]=g end
        g[#g+1]=u
    end
    return groups
end

-- Where a group is from a point: its nearest member's distance, its centre's bearing and height,
-- the smallest arc of bearings that holds every member, its width across, and the member
-- nearest its centre (the one its ping sounds on: the centre itself may be in a wall).
function M.place(group,from)
    local cx,cy,cz,near=0,0,0,math.huge
    local angles={}
    for _,u in ipairs(group) do
        local p=u.position
        cx,cy,cz=cx+p[1],cy+p[2],cz+p[3]
        local d=flat(from,p)
        if d<near then near=d end
        if d>=HERE then angles[#angles+1]=yaw(from,p) end
    end
    local k=#group
    local centre={cx/k,cy/k,cz/k}
    local arc,first,last=0,nil,nil
    table.sort(angles)
    if #angles>0 then
        -- The arc is the full turn less the widest gap between neighbouring bearings; it runs
        -- clockwise from the bearing after that gap to the one before it.
        local widest,at=-1,1
        for i=1,#angles do
            local nextAngle=i<#angles and angles[i+1] or angles[1]+360
            if nextAngle-angles[i]>widest then widest,at=nextAngle-angles[i],i end
        end
        arc=360-widest; first=angles[at%#angles+1]; last=angles[at]
    end
    local width,middle,best=0,nil,math.huge
    for i,u in ipairs(group) do
        for j=i+1,k do width=math.max(width,flat(u.position,group[j].position)) end
        local d=flat(u.position,centre)
        if d<best then middle,best=u,d end
    end
    return {near=near,bearing=yaw(from,centre),rise=centre[2]-from[2],arc=arc,first=first,last=last,
        width=width,middle=middle,around=arc>M.AROUND,here=#angles==0}
end

-- "2 Goblin, 1 Worg": the same name counted, most first; one of a name is its name alone.
function M.names(group)
    local count,order={},{}
    for _,u in ipairs(group) do
        if not count[u.name] then count[u.name]=0; order[#order+1]=u.name end
        count[u.name]=count[u.name]+1
    end
    local first={}
    for i,name in ipairs(order) do first[name]=i end
    table.sort(order,function(a,b)
        if count[a]~=count[b] then return count[a]>count[b] end
        return first[a]<first[b]
    end)
    local out={}
    for _,name in ipairs(order) do out[#out+1]=count[name]>1 and (count[name].." "..name) or name end
    return table.concat(out,", ")
end

-- words: T(key,fallback), F(key,fallback,...), plural(count,key,word), compass(yaw) -> word,
-- length(metres) -> "8.0 m", downed -> the game's word for it.
local function direction(place,words)
    if place.here then return words.T("Here","here") end
    if place.around then return words.T("FieldAround","around") end
    if place.arc>M.SPAN then
        return words.F("FieldSpan","%s to %s",words.compass(place.first),words.compass(place.last))
    end
    return words.compass(place.bearing)
end
local function farWord(place,words)
    if place.near<=M.CLOSE then return words.T("FieldClose","close") end
    if place.near>M.FAR then return words.T("FieldFar","far") end
end
local function height(place,words)
    if place.rise>M.CLIMB then return words.T("Above","above") end
    if place.rise< -M.CLIMB then return words.T("Below","below") end
end
-- "Spider far west, above": the distance word before the direction (the player's order).
local function short(label,place,words)
    local where={}
    if not place.here then where[#where+1]=farWord(place,words) end
    where[#where+1]=direction(place,words)
    local text=label.." "..table.concat(where," ")
    local h=height(place,words)
    return h and (text..", "..h) or text
end
-- "2 Goblin, 8.0 m north, 6.0 m across, above": the list's line, in metres.
local function long(label,place,words)
    local text=label..", "..(place.here and direction(place,words) or (words.length(place.near).." "..direction(place,words)))
    if place.width>=1 then text=text..", "..words.F("FieldAcross","%s across",words.length(place.width)) end
    local h=height(place,words)
    return h and (text..", "..h) or text
end
local function partyNames(group,words)
    local out={}
    for _,u in ipairs(group) do out[#out+1]=u.downed and (u.name.." "..words.downed) or u.name end
    return table.concat(out,", ")
end

-- units: the living people, each {name, position, side = "enemies" | "allies" | "neutrals",
-- party, downed, actor}; the controlled character among the allies, marked actor, and the
-- party's members marked party. Allies outside the party (a summons, a friendly stranger) are
-- groups like any other, after the enemies and before the neutrals; only the party is judged
-- together or apart. from: the point places are said from. self: where the controlled character
-- stands; the party is judged from there wherever the cursor is.
function M.read(units,from,self)
    local sides={enemies={},allies={},neutrals={}}
    local party,friends={},{}
    for _,u in ipairs(units) do
        if sides[u.side] then local s=sides[u.side]; s[#s+1]=u end
        if u.side=="allies" then
            if u.party or u.actor then party[#party+1]=u else friends[#friends+1]=u end
        end
    end
    local report={counts={enemies=#sides.enemies,allies=#sides.allies,neutrals=#sides.neutrals},groups={}}
    for _,side in ipairs({"enemies","allies","neutrals"}) do
        local list={}
        for _,g in ipairs(M.chain(side=="allies" and friends or sides[side])) do list[#list+1]={side=side,units=g,place=M.place(g,from)} end
        table.sort(list,function(a,b) return a.place.near<b.place.near end)
        for _,g in ipairs(list) do report.groups[#report.groups+1]=g end
    end
    -- The party: the group the controlled character is in, and every group apart from it.
    if #party>1 then
        local home,apart
        apart={}
        for _,g in ipairs(M.chain(party)) do
            local mine=false
            for _,u in ipairs(g) do if u.actor then mine=true end end
            if mine then home=g else apart[#apart+1]={units=g,place=M.place(g,self)} end
        end
        table.sort(apart,function(a,b) return a.place.near<b.place.near end)
        report.party={home=home or {},apart=apart,units=party}
    end
    return report
end

local function countsText(report,words)
    local c,parts=report.counts,{}
    -- The character alone is nobody around, not "1 ally".
    if c.enemies+c.neutrals==0 and c.allies<=1 then return words.T("FieldNobody","Nobody around") end
    if c.enemies>0 then parts[#parts+1]=words.plural(c.enemies,"FieldEnemy","enemy") end
    if c.allies>0 then parts[#parts+1]=words.plural(c.allies,"FieldAlly","ally") end
    if c.neutrals>0 then parts[#parts+1]=words.plural(c.neutrals,"FieldNeutral","neutral") end
    if #parts==0 then return words.T("FieldNobody","Nobody around") end
    return table.concat(parts,", ")
end
local function partyText(report,words,place)
    local p=report.party
    if not p then return nil end
    if #p.apart==0 then return words.T("FieldPartyTogether","Party together") end
    local outs={}
    for _,g in ipairs(p.apart) do outs[#outs+1]=place(partyNames(g.units,words),g.place,words) end
    if #p.home>1 then return words.F("FieldPartyExcept","Party together, except %s",table.concat(outs,"; ")) end
    return words.F("FieldPartyApart","Party apart: %s",table.concat(outs,"; "))
end
local function lead(fromWord,text) return fromWord and (fromWord..": "..text) or text end

-- U: "5 enemies, 4 allies. Party together, except Astarion far north. 2 Goblin close north.
-- Spider far west, above." fromWord: said first when places are not said from the character.
function M.line(report,words,fromWord)
    local parts={lead(fromWord,countsText(report,words))}
    parts[#parts+1]=partyText(report,words,short)
    for i,g in ipairs(report.groups) do
        if i>M.SHOWN then
            -- Joined to the last group said, not a sentence of its own.
            parts[#parts]=parts[#parts]..", "..words.F("FieldAndMore","and %s",words.plural(#report.groups-M.SHOWN,"FieldGroup","group"))
            break
        end
        parts[#parts+1]=short(M.names(g.units),g.place,words)
    end
    return table.concat(parts,". ")
end

-- Shift+U: the counts, the party, then every group: enemies, allies outside the party, neutrals,
-- nearest first. Each row but the counts holds its members (Enter lists them) and the unit its
-- ping sounds on; the party's row is marked party, its members said from the character.
function M.rows(report,words,fromWord)
    local rows={{text=lead(fromWord,countsText(report,words))}}
    if report.party then
        local p=report.party
        local ping=p.apart[1] and p.apart[1].place.middle
        rows[#rows+1]={text=partyText(report,words,long),members=p.units,ping=ping,party=true}
    end
    for _,g in ipairs(report.groups) do
        rows[#rows+1]={text=long(M.names(g.units),g.place,words),members=g.units,ping=g.place.middle}
    end
    return rows
end

return M
