-- Altered BG3 port of Wrath Access's sonar, wall and slope feedback.
local M={}
function M.new(host)
    local a={last={},nextPing=0,index=0,slope=0,lastHeight=nil,slopeUntil=0,lastWalls=-math.huge,wallGains={0,0,0,0},wallDistances={}}
    local sounds={enemies="units-enemy",allies="units-ally",neutrals="units-neutral",corpses="loot-corpse",doors="door",
        containers="loot-chest",items="loot-single",objects="mechanism",exits="transition",
        hazards="hazard-zone",traps="trap",markers="unknown",unexplored="unknown",quests="buff-zone",marks="loot-stash"}
    local function spatial(from,to,facing)
        local dx,dz=to[1]-from[1],to[3]-from[3]
        local r=facing*math.pi/180
        local right,ahead=dx*math.cos(r)-dz*math.sin(r),dx*math.sin(r)+dz*math.cos(r)
        local dy=to[2]-from[2]
        local distance=math.sqrt(dx*dx+dz*dz+dy*dy)
        return math.max(-1,math.min(1,right/2.5)),1/(1+distance/3),ahead<0 and 0.65 or 1,
            2^(math.max(-4,math.min(4,dy/3))/12)
    end
    function a.cue(name,from,to,facing,gain,pitch)
        local pan,volume,rear,height=spatial(from,to,facing)
        return host.cue(name,(gain or 0.65)*volume*rear,pan,(pitch or 1)*height)
    end
    function a.review(item,state)
        local route=host.path(state.actor.position,item.position,state.actor.entity,item.entity,item.near)
        local name=route and route.reached and (route.straight and "review_straight" or "review_path") or "review_unreachable"
        if route and route.visible==false then name="review_los" end
        a.cue(name,state.cursor,item.position,state.facing,state.config.volume)
    end
    function a.stop()
        host.audioActive(false); host.stopAudio(); a.lastHeight=nil; a.slope=0
    end
    function a.tick(state,now,moving)
        local cfg=state.config
        local enabled=state.enabled and state.overlay~="off" and not state.menu
        host.audioActive(enabled)
        if not enabled then a.lastHeight=nil; return end
        local cursor=state.cursor
        local wall=(cfg.walls=="continuous" or cfg.walls=="moving" and moving or state.held.holdWalls)
        local radians=state.facing*math.pi/180
        local directions={{math.sin(radians),math.cos(radians),0},
            {-math.sin(radians),-math.cos(radians),0},{math.cos(radians),-math.sin(radians),1},
            {-math.cos(radians),math.sin(radians),-1}}
        -- The walls are measured again while a move is tried (pressing against a wall included),
        -- when the cursor, the facing, the range or the tones being on changed, and once a second
        -- while all stand still, for a door that opens beside a resting cursor. A resting
        -- cursor's tones keep sounding from the distances measured: twelve traces a second found
        -- the same walls again (2026-12-07, the d-pad lag).
        local measure=now-a.lastWalls>=0.08 and (moving or now-a.lastWalls>=1 or a.wallsOn~=wall or a.wallsFacing~=state.facing
            or a.wallsRange~=cfg.wallRange or not a.wallsAt or a.wallsAt[1]~=cursor[1] or a.wallsAt[2]~=cursor[2] or a.wallsAt[3]~=cursor[3])
        for i,dir in ipairs(directions) do
            if measure then
                a.wallDistances[i]=nil
                if wall then
                    local hit=(host.wallTrace or host.trace)(cursor,{cursor[1]+dir[1]*cfg.wallRange,cursor[2],cursor[3]+dir[2]*cfg.wallRange})
                    if hit then a.wallDistances[i]=math.sqrt((hit[1]-cursor[1])^2+(hit[3]-cursor[3])^2) end
                end
            end
            local distance=a.wallDistances[i]
            a.wallGains[i]=distance and math.max(0,1-distance/cfg.wallRange)^2*cfg.volume*0.4*(i==2 and 0.55 or 1) or 0
            host.loop(i-1,"walltones/1/"..({"north","south","east","west"})[i],wall and a.wallGains[i] or 0,dir[3],1)
        end
        if measure then a.lastWalls=now; a.wallsOn=wall; a.wallsFacing=state.facing; a.wallsRange=cfg.wallRange; a.wallsAt={cursor[1],cursor[2],cursor[3]} end
        if cfg.slope and a.lastHeight then
            local dy=cursor[2]-a.lastHeight
            if math.abs(dy)>0.001 and math.abs(dy)<3 then
                a.slope=math.max(-18,math.min(18,a.slope+dy/0.3048*2)); a.slopeUntil=now+0.25
            end
        end
        a.lastHeight=cursor[2]
        if now>a.slopeUntil+0.1 then a.slope=0 end
        host.loop(4,a.slope>=0 and "up" or "down",cfg.slope and now<a.slopeUntil and cfg.volume*0.25 or 0,0,2^(math.abs(a.slope)/12))
        local sonar=cfg.sonar=="continuous" or cfg.sonar=="moving" and moving or state.held.holdSonar
        if sonar and now>=a.nextPing and #state.items>0 then
            a.index=a.index%#state.items+1
            local item=state.items[a.index]
            -- The party walks with the player, so its pings would never stop: heard only while
            -- the scanner is on Characters (all or allies), and the player's own one never.
            local quiet=item.party and (not state.partyAudible or state.actor and item.id==state.actor.id)
            if item.distance<=cfg.sonarRange and not quiet then a.cue(sounds[item.kind] or "unknown",cursor,item.position,state.facing,cfg.volume) end
            a.nextPing=now+(a.index==#state.items and 0.8 or 0.12)
        end
    end
    return a
end
return M
