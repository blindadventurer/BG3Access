-- Altered BG3 port of Wrath Access's sonar, wall and slope feedback.
local M={}
-- The wall tones' "changes" mode (a11y-world-radar): each verdict and the sound it makes.
-- "tone" is a short burst of that direction's own wall tone. An opening is a whistle, rising
-- ahead, level to the sides and falling behind ("radar/open" plays radar/open-ahead, -side or
-- -behind), the second voice of poe2-access's radar, ahead and behind set further apart
-- (1000-2000 Hz and 400-200 Hz, theirs both from 600) to be told apart by ear; one into fog
-- is `unknown`, the sonar's sound for unexplored ground (the exit earcon is the sonar's exits).
-- An edge, a drop to fall down, is a low gust falling away (radar/edge, tools/render-edge-sound.py),
-- not `down`, which the height tone plays. A drop deep enough to hurt (a fall) is the hazard
-- sound: falling there costs health as fire does. The others are the layer's earcons. A
-- world-navigation.json "radarSounds" table overrides any.
local radarSounds={wall="tone",small="tone",open="radar/open",unexplored="unknown",door="door",edge="radar/edge",fall="hazard-zone",hazard="hazard-zone"}
local burstLength={wall=0.18,small=0.07,open=0.18,unexplored=0.18}
local whistle={"ahead","behind","side","side"}
local RADAR_SETTLE=0.5
-- The walk under the radar, for its log: where the stick pushed (the listener facing plus the
-- stick's angle, up on the stick being ahead), where the character went and how fast, every
-- WALK_EVERY seconds while the stick is pushed or the character moves. "stuck" is a push that
-- moved under WALK_STILL metres a second, "slide" one that went more than WALK_SLIDE degrees off
-- the push: the two a walker must tell apart, measured before any sound is given to either.
local WALK_EVERY,WALK_STILL,WALK_SLIDE=0.25,0.15,25
-- A slide is heard; stuck stays silent (the player's choice, 2026-12-08). The game's stick walk
-- either moves at full pace or not at all (810 of 838 stuck samples were 0.00 m/s), so a slide
-- is the game steering round what stands across the push. Off the push alone is not enough: on
-- the walk of 2026-12-08, 114 of 269 such samples came right after the stick had turned, the
-- character still turning, and 95 of 160 such stretches lasted one sample. So the stick must be
-- held (turned at most SLIDE_STEADY degrees since the last sample) and the walk off the push
-- SLIDE_SAMPLES samples in a row: 33 slides remained, 55 degrees off on average. While one lasts,
-- each sample plays a soft burst of the wall tone on the wall's side: across the push, on the
-- side the walk was turned away from, long enough (0.12 s) to outlast a slow world tick.
local SLIDE_STEADY,SLIDE_SAMPLES,SLIDE_BURST,SLIDE_GAIN=10,2,0.12,0.2
local SLOT_AT={1,3,2,4}
local SLOT_NAME={"ahead","behind","right","left"}
-- The audio glossary of the mod settings (a11y-world, settings.play): every sound the layer
-- plays, with what it means, in the order a player meets them. An entry of several sounds plays
-- them together, as play layers them; pan and pitch are play's where they are the meaning (a
-- wall on the right is heard on the right, leaving a hazard lower than entering it).
M.GLOSSARY={
    {id="Enemy",label="Enemy",sounds={"units-enemy"}},
    {id="Ally",label="Ally",sounds={"units-ally"}},
    {id="Neutral",label="Neutral character",sounds={"units-neutral"}},
    {id="Corpse",label="Body",sounds={"loot-corpse"}},
    {id="Container",label="Container",sounds={"loot-chest"}},
    {id="Item",label="Item",sounds={"loot-single"}},
    {id="Object",label="Usable object, such as a lever",sounds={"mechanism"}},
    {id="Door",label="Door",sounds={"door"}},
    {id="Exit",label="Exit to another area",sounds={"transition"}},
    {id="Trap",label="Trap",sounds={"trap"}},
    {id="Hazard",label="Hazard, such as fire or acid, or a drop deep enough to hurt",sounds={"hazard-zone"}},
    {id="HazardLeft",label="Cursor leaves a hazard",sounds={"hazard-zone"},pitch=0.7},
    {id="Quest",label="Quest target",sounds={"buff-zone"}},
    {id="Mark",label="Own mark",sounds={"loot-stash"}},
    {id="Unexplored",label="Unexplored place or map marker",sounds={"unknown"}},
    {id="ObjectEnter",label="Cursor moves onto an object",sounds={"object_enter"}},
    {id="ObjectExit",label="Cursor moves off an object",sounds={"object_exit"}},
    {id="FogEnter",label="Cursor enters unexplored ground",sounds={"fog_enter"}},
    {id="FogExit",label="Cursor leaves unexplored ground",sounds={"fog_exit"}},
    {id="Compass",label="Turning passes a compass direction",sounds={"compass_north"}},
    {id="Up",label="Height tone: the cursor reaches higher ground",sounds={"up"}},
    {id="Down",label="Height tone: the cursor reaches lower ground",sounds={"down"}},
    {id="Straight",label="Target reachable in a straight line",sounds={"review_straight"}},
    {id="Path",label="Target reachable by a path",sounds={"review_path"}},
    {id="Unreachable",label="Target unreachable",sounds={"review_unreachable"}},
    {id="OutOfSight",label="Target out of sight",sounds={"review_los"}},
    {id="WallAhead",label="Wall tone: wall ahead",sounds={"walltones/1/north"}},
    {id="WallBehind",label="Wall tone: wall behind",sounds={"walltones/1/south"}},
    {id="WallRight",label="Wall tone: wall on the right",sounds={"walltones/1/east"},pan=1},
    {id="WallLeft",label="Wall tone: wall on the left",sounds={"walltones/1/west"},pan=-1},
    {id="OpenAhead",label="Radar: the way opens ahead",sounds={"radar/open-ahead"}},
    {id="OpenSide",label="Radar: the way opens to the side",sounds={"radar/open-side"}},
    {id="OpenBehind",label="Radar: the way opens behind",sounds={"radar/open-behind"}},
    {id="Edge",label="Radar: an edge, a drop you can walk off",sounds={"radar/edge"}},
    {id="Melee",label="Planned spot: a melee attack reaches an enemy",sounds={"combat/melee"}},
    {id="Ranged",label="Planned spot: a ranged attack reaches an enemy",sounds={"combat/ranged"}},
    {id="Safe",label="Planned spot: no enemy can reach it",sounds={"combat/safe"}},
    {id="Abjuration",label="Planned spot: the readied abjuration spell reaches an enemy",sounds={"combat/abjuration"}},
    {id="Conjuration",label="Planned spot: the readied conjuration spell reaches an enemy",sounds={"combat/conjuration"}},
    {id="Divination",label="Planned spot: the readied divination spell reaches an enemy",sounds={"combat/divination"}},
    {id="Enchantment",label="Planned spot: the readied enchantment spell reaches an enemy",sounds={"combat/enchantment"}},
    {id="Evocation",label="Planned spot: the readied evocation spell reaches an enemy",sounds={"combat/evocation"}},
    {id="Illusion",label="Planned spot: the readied illusion spell reaches an enemy",sounds={"combat/illusion"}},
    {id="Necromancy",label="Planned spot: the readied necromancy spell reaches an enemy",sounds={"combat/necromancy"}},
    {id="Transmutation",label="Planned spot: the readied transmutation spell reaches an enemy",sounds={"combat/transmutation"}},
}
function M.new(host)
    local a={last={},nextPing=0,index=0,lastHeight=nil,lastWalls=-math.huge,wallGains={0,0,0,0},
        wallDistances={},nextRadar=0,radarQueue={},bursts={},badSound={}}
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
        local route=(host.keptRoute and function(...) return host.keptRoute("path",...) end or host.path)(
            state.actor.position,item.position,state.actor.entity,item.entity,item.near)
        local name=route and route.reached and (route.straight and "review_straight" or "review_path") or "review_unreachable"
        if route and route.visible==false then name="review_los" end
        a.cue(name,state.cursor,item.position,state.facing,state.config.volume)
    end
    function a.stop()
        host.audioActive(false); host.stopAudio(); a.lastHeight=nil
        a.radarQueue={}; a.bursts={}; if host.radarReset then host.radarReset() end
    end
    -- One radar verdict, panned like the wall tone of its direction, quieter the further the
    -- way ends or opens, and lower behind (D2R tells front from back by pitch).
    local function radarCue(e,cfg,dir,now)
        local i=e.index
        local reach=math.max(0.5,e.reading and e.reading.reach or 1)
        local gain=cfg.volume*0.5/(1+reach/3)*(i==2 and 0.55 or 1)
        local pitch=i==2 and 0.84 or 1
        local kind=e.kind=="open" and e.unexplored and "unexplored" or e.kind
        local override=type(cfg.radarSounds)=="table" and type(cfg.radarSounds[kind])=="string" and cfg.radarSounds[kind] or nil
        local function play(name)
            if name=="radar/open" then name=name.."-"..whistle[i] end
            if name~="tone" then return host.cue(name,gain*1.3,dir[3],pitch) end
            if not burstLength[kind] then return false end
            a.bursts[i]={untilAt=now+burstLength[kind],gain=gain,pitch=pitch}
            return true
        end
        if override and play(override) then return end
        -- An override that names no sound (a typo in world-navigation.json) is said once in the
        -- diagnostics, and the verdict keeps its own sound rather than going silent.
        if override and not a.badSound[kind..override] then
            a.badSound[kind..override]=true
            if host.diagnostic then host.diagnostic("radar-sound-missing",{kind=kind,name=override}) end
        end
        play(radarSounds[kind])
    end
    local function sampleWalk(state,now)
        if now-(a.walkAt or -math.huge)<WALK_EVERY then return end
        local p=state.actor and state.actor.position
        if not p then return end
        a.walkAt=now
        local sx,sy,pushed
        if host.stick then sx,sy,pushed=host.stick() end
        local push=sx and (sx~=0 or sy~=0) and (state.facing+math.atan(sx,-sy)*180/math.pi)%360 or nil
        local last=a.walkLast
        a.walkLast={p={p[1],p[2],p[3]},t=now,push=push}
        if not last then return end
        local dx,dz=p[1]-last.p[1],p[3]-last.p[3]
        local moved=math.sqrt(dx*dx+dz*dz)
        if not pushed and moved<0.02 then a.slideRun=0; return end
        local speed=moved/math.max(now-last.t,1e-3)
        local went=moved>=0.05 and (math.atan(dx,dz)*180/math.pi)%360 or nil
        local turn=push and went and (went-push+180)%360-180 or nil
        local off=turn and math.abs(turn) or nil
        local class=not pushed and "not pushed" or speed<WALK_STILL and "stuck" or off and off>WALK_SLIDE and "slide" or "free"
        local steady=push and last.push and math.abs((push-last.push+180)%360-180)<=SLIDE_STEADY
        a.slideRun=class=="slide" and steady and (a.slideRun or 0)+1 or 0
        local heard=""
        if a.slideRun>=SLIDE_SAMPLES then
            local wall=(went+(turn>0 and -90 or 90))%360
            local i=SLOT_AT[math.floor(((wall-state.facing)%360+45)%360/90)+1]
            a.bursts[i]={untilAt=now+SLIDE_BURST,gain=state.config.volume*SLIDE_GAIN*(i==2 and 0.55 or 1),pitch=i==2 and 0.84 or 1}
            heard=", heard "..SLOT_NAME[i]
        end
        if host.radarLog then
            host.radarLog(string.format("walk at %.1f,%.1f,%.1f facing %.0f stick %s%s, went %s at %.2f m/s%s: %s%s",
                p[1],p[2],p[3],state.facing,sx and string.format("%.2f,%.2f",sx,sy) or "none",push and string.format(" (push %.0f)",push) or "",
                went and string.format("%.0f",went) or "nowhere",speed,off and string.format(", %.0f off the push",off) or "",class,heard))
        end
    end
    function a.tick(state,now,moving)
        local cfg=state.config
        local enabled=state.enabled and state.overlay~="off" and not state.menu
        host.audioActive(enabled)
        if not enabled then a.lastHeight=nil; return end
        local cursor=state.cursor
        local wall=(cfg.walls=="continuous" or cfg.walls=="moving" and moving or state.held.holdWalls)
        local changes=cfg.walls=="changes" and not wall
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
            local burst=changes and a.bursts[i]; if burst and now>=burst.untilAt then burst=nil end
            host.loop(i-1,"walltones/1/"..({"north","south","east","west"})[i],wall and a.wallGains[i] or burst and burst.gain or 0,dir[3],burst and burst.pitch or 1)
        end
        if measure then a.lastWalls=now; a.wallsOn=wall; a.wallsFacing=state.facing; a.wallsRange=cfg.wallRange; a.wallsAt={cursor[1],cursor[2],cursor[3]} end
        -- "changes": a poll 50 ms after the last, at the cursor; the cues of one poll 50 ms
        -- apart, most urgent first. Leaving the mode forgets the verdicts, so returning to it
        -- starts silently.
        if changes and host.radar then
            -- Asked while the cursor moves or turns, and for RADAR_SETTLE after: the radar's own
            -- rule confirms a flip once the cursor has stood still 0.3 s. Then not again until it
            -- moves: a resting cursor's polls found nothing new (2026-12-07, the d-pad lag).
            if not a.radarAt or a.radarAt[1]~=cursor[1] or a.radarAt[2]~=cursor[2] or a.radarAt[3]~=cursor[3]
                or a.radarFacing~=state.facing then
                a.radarAt,a.radarFacing,a.radarMovedAt={cursor[1],cursor[2],cursor[3]},state.facing,now
            end
            sampleWalk(state,now)
            local resting=now-a.radarMovedAt>=RADAR_SETTLE
            -- What the radar still waited on when it went quiet is logged (host.radarRest).
            if resting and not a.radarResting and host.radarRest then host.radarRest() end
            a.radarResting=resting
            if now>=a.nextRadar and not resting then
                local delay=0
                for _,e in ipairs(host.radar(cursor,state.facing) or {}) do
                    if radarSounds[e.kind] then a.radarQueue[#a.radarQueue+1]={at=now+delay,event=e}; delay=delay+0.05 end
                end
                a.nextRadar=host.time()+0.05
            end
            while a.radarQueue[1] and now>=a.radarQueue[1].at do
                local e=table.remove(a.radarQueue,1).event
                radarCue(e,cfg,directions[e.index],now)
            end
        elseif a.radarOn then
            a.radarQueue={}; a.bursts={}; a.radarAt=nil; if host.radarReset then host.radarReset() end
        end
        a.radarOn=changes
        -- The height tone: one short "up" or "down" each time the cursor has climbed or dropped
        -- the game's high-ground height (HighGroundThreshold, 2.3 m: an attack from that much
        -- above gains +2, from below loses 2) since the last one, or since the cursor was set
        -- down somewhere new (lastHeight nil). Until 2026-12-09 it was a loop sounding every
        -- change over a millimetre, its pitch the sum of them all; the AI grid's floor is never
        -- level, so it played over all walkable ground and told nothing.
        if a.lastHeight==nil then a.lastHeight=cursor[2]
        else
            local dy=cursor[2]-a.lastHeight
            if math.abs(dy)>=(host.extraData and host.extraData("HighGroundThreshold",2.3) or 2.3) then
                if cfg.slope then host.cue(dy>0 and "up" or "down",cfg.volume*0.5,0,1) end
                a.lastHeight=cursor[2]
            end
        end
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
