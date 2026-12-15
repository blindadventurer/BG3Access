-- Adapted from Wrath Access's exploration bindings (Bradley Renshaw, 2026).
-- Altered port for BG3; see assets/world-navigation/LICENSE-wotr.txt.
local M = {}
M.scan = { A=4,B=5,C=6,D=7,E=8,F=9,G=10,H=11,I=12,J=13,K=14,L=15,M=16,
    N=17,O=18,P=19,Q=20,R=21,S=22,T=23,U=24,V=25,W=26,X=27,Y=28,Z=29,
    RETURN=40,ESCAPE=41,BACKSPACE=42,TAB=43,SPACE=44,MINUS=45,EQUALS=46,
    LEFTBRACKET=47,RIGHTBRACKET=48,BACKSLASH=49,SEMICOLON=51,APOSTROPHE=52,
    COMMA=54,PERIOD=55,SLASH=56,F1=58,F2=59,F3=60,F4=61,F5=62,F6=63,
    F7=64,F8=65,F9=66,F10=67,F11=68,F12=69,HOME=74,PAGEUP=75,DELETE=76,
    END=77,PAGEDOWN=78,RIGHT=79,LEFT=80,DOWN=81,UP=82,KP_ENTER=88,KP_5=93 }
function M.chord(key, modifiers) return assert(M.scan[key],key)+(modifiers or 0)*512 end
function M.label(chord)
    local key,mods=chord%512,math.floor(chord/512)
    local name="Key "..key
    for k,v in pairs(M.scan) do if v==key then name=k; break end end
    return (mods&2~=0 and "Ctrl+" or "")..(mods&1~=0 and "Shift+" or "")
        ..(mods&4~=0 and "Alt+" or "")..name
end
local function bind(id,label,keys,mods,repeatable,held)
    local chords={}; for _,key in ipairs(keys) do chords[#chords+1]=M.chord(key,mods) end
    return {id=id,label=label,chords=chords,repeatable=repeatable==true,held=held==true}
end
M.defaults={
    bind("toggle","Navigation focus",{"A"},3), bind("settings","Navigation settings",{"M"},3),
    bind("forward","Move cursor forward",{"W","UP"},0,false,true),
    bind("backward","Move cursor backward",{"S","DOWN"},0,false,true),
    bind("left","Move cursor left",{"A","LEFT"},0,false,true),
    bind("right","Move cursor right",{"D","RIGHT"},0,false,true),
    bind("stepForward","Step cursor forward",{"W","UP"},1,false,true),
    bind("stepBackward","Step cursor backward",{"S","DOWN"},1,false,true),
    bind("stepLeft","Step cursor left",{"A","LEFT"},1,false,true),
    bind("stepRight","Step cursor right",{"D","RIGHT"},1,false,true),
    bind("turnLeft","Turn listener left",{"Q"},0,false,true),
    bind("turnRight","Turn listener right",{"E"},0,false,true),
    bind("turnStepLeft","Turn left 45 degrees",{"Q"},1),
    bind("turnStepRight","Turn right 45 degrees",{"E"},1),
    bind("next","Next scanner item",{"PAGEDOWN"},0,true),
    bind("previous","Previous scanner item",{"PAGEUP"},0,true),
    bind("categoryNext","Next scanner category",{"PAGEDOWN"},2,true),
    bind("categoryPrevious","Previous scanner category",{"PAGEUP"},2,true),
    bind("subcategoryNext","Next scanner subcategory",{"PAGEDOWN"},1,true),
    bind("subcategoryPrevious","Previous scanner subcategory",{"PAGEUP"},1,true),
    bind("reviewToCursor","Move cursor to review target",{"HOME","SLASH"}),
    -- Not numpad 5 as well: mod keys stay off the numpad, NVDA's own (the player's rule).
    bind("position","Announce cursor position",{"K"}),
    bind("partyPosition","Announce character position",{"K"},1),
    bind("interactReview","Interact with review target",{"I"}),
    bind("menuReview","Game menu for review target",{"I"},1),
    -- The quest guide (the player's choice, 2026-11-30): go toward the selected target along
    -- the game's own route, even out of sight. The game has Delete only as a second camera
    -- rotate key (Q stays) and as UIDelete in its own screens, where this layer is not active.
    bind("guide","Go toward the quest target",{"DELETE"}),
    bind("stopWalk","Stop walking",{"DELETE"},1),
    -- How far is left to the walk's target, or to the selected object, from the character
    -- (the player's wish, 2026-12-13). End, beside Delete (the player's choice that day): the
    -- game has it only as the second camera rotate key, and the mod holds the camera north.
    bind("howFar","How far to the target",{"END"}),
    bind("interactCursor","Interact at cursor",{"RETURN"}),
    -- With some targets of several taken (Magic Missile, Sleep): cast with those, the game's
    -- "cast anyway". Shift+I is the game menu.
    bind("castNow","Cast with the targets chosen",{"RETURN"},1),
    bind("move","Move to cursor",{"BACKSPACE"}), bind("recenter","Recenter on character",{"C"}),
    bind("where","Where am I",{"Z"}), bind("describe","Describe review target",{"X"}),
    bind("describePlace","Describe current place",{"X"},1),
    bind("enemies","Review enemies",{"PERIOD"},0,true),
    bind("enemiesPrevious","Review previous enemy",{"PERIOD"},1,true),
    bind("allies","Review allies",{"COMMA"},0,true),
    bind("alliesPrevious","Review previous ally",{"COMMA"},1,true),
    bind("neutrals","Review neutral characters",{"N"},0,true),
    bind("neutralsPrevious","Review previous neutral character",{"N"},1,true),
    bind("objects","Review interactables",{"M"},0,true),
    bind("objectsPrevious","Review previous interactable",{"M"},1,true),
    bind("markers","Review points of interest",{"B"},0,true),
    bind("markersPrevious","Review previous point of interest",{"B"},1,true),
    bind("exits","Review exits",{"V"},0,true),
    bind("exitsPrevious","Review previous exit",{"V"},1,true),
    bind("upFloor","Follow surface up",{"COMMA"},2),
    bind("downFloor","Follow surface down",{"PERIOD"},2),
    bind("ping","Ping review target",{"SEMICOLON"}),
    -- Free in the game and in NVDA (no Insert, CapsLock or numpad).
    bind("mark","Place or remove mark",{"B"},3),
    -- Follow or stop following the quest selected in Quest targets (the game has no tracking).
    bind("followQuest","Follow or unfollow quest",{"F"},3),
    bind("overlay","Cycle navigation overlay",{"O"},3),
    bind("wallMode","Cycle wall tones",{"F1"},3),
    bind("sonarMode","Cycle sonar",{"F2"},3),
    bind("holdWalls","Play wall tones while held",{"F1"},1,false,true),
    bind("holdSonar","Play sonar while held",{"F2"},1,false,true),
    bind("inspectReview","Inspect review target",{"Y"}),
    bind("inspectCursor","Inspect target under cursor",{"APOSTROPHE"}),
    -- Combat (a11y-combat.lua). The game's own Tab, R, U, L and O moved to Ctrl
    -- (tools/rebind-vanilla.ps1).
    bind("combatHud","Open the action bar",{"TAB"}),
    bind("combatStatus","Character status",{"R"}),
    bind("combatOrder","Turn order",{"R"},1),
    bind("combatSummary","Who is around",{"U"}),
    bind("fieldList","List who is around",{"U"},1),
    bind("combatLog","Combat log, older line",{"L"},0,true),
    bind("combatLogNewer","Combat log, newer line",{"L"},1,true),
    bind("aimDetails","Aiming details",{"O"}),
    -- Beside the ping, on the key right of L (Semicolon on US layouts, Ö on German ones), as
    -- Rogue Trader Access's threat key.
    bind("combatThreat","Who can reach the spot",{"SEMICOLON"},1),
    -- The keys that matter here, said (a11y-world's keyHelp; the graph names a window's own).
    bind("keyHelp","Name the keys",{"F1"},2),
}
-- The pad (controller plan 5a): hold B for navigation, hold Back for information; a lone
-- tap of either goes back to the game. Same action ids as the keys above. SDL controller
-- button numbers; a chord is button + (modifier + 1) * 32, as the extender's PadInput
-- encodes it. armed: the action taken instead while a combat action is readied.
M.padButtons={A=0,B=1,X=2,Y=3,BACK=4,GUIDE=5,START=6,LEFTSTICK=7,RIGHTSTICK=8,
    LEFTSHOULDER=9,RIGHTSHOULDER=10,DPAD_UP=11,DPAD_DOWN=12,DPAD_LEFT=13,DPAD_RIGHT=14,
    -- The triggers, axes in SDL, as the extender's PadInput gives them: TriggerFirst 22.
    LEFTTRIGGER=22,RIGHTTRIGGER=23,
    -- Both triggers pulled together, one more virtual button (the extender's TriggerPair).
    TRIGGERS=21,
    -- Left stick flicks under a held modifier, given when the stick comes back to the middle
    -- (the extender's PadInput: FlickFirst 24, eight directions clockwise from up).
    FLICK_UP=24,FLICK_UP_RIGHT=25,FLICK_RIGHT=26,FLICK_DOWN_RIGHT=27,
    FLICK_DOWN=28,FLICK_DOWN_LEFT=29,FLICK_LEFT=30,FLICK_UP_LEFT=31}
function M.padChord(button,modifier)
    return assert(M.padButtons[button],button)+(modifier and assert(M.padButtons[modifier],modifier)+1 or 0)*32
end
-- plain: a bare button, taken only on the plain world HUD (no readied action, no radial).
-- tap: the game's own button, handed back to it instead of an action.
local function pad(id,modifier,button,armed) return {id=id,chord=M.padChord(button,modifier),armed=armed} end
-- aiming: also taken while an action is readied (not on the radial), so the game's own button
-- stays under B there too (2026-12-04: bare d-pad down, the game's Examine, opened unasked).
local function bare(id,button,aiming) return {id=id,chord=M.padChord(button),plain=true,aiming=aiming} end
-- label: what the game does with that button, for the key list.
local function tap(modifier,button,gameButton,label) return {tap=gameButton,label=label,chord=M.padChord(button,modifier)} end
-- step: one cell of the keyboard's Shift+W, A, S, D (dx right, dz forward), from a stick flick.
local function flick(button,dx,dz) return {step={dx,dz},chord=M.padChord(button,"B")} end
-- Both layouts.
M.pad={
    pad("subcategoryNext","B","RIGHTSHOULDER"), pad("subcategoryPrevious","B","LEFTSHOULDER"),
    pad("interactReview","B","A"), pad("describe","B","Y"),
    pad("menuReview","B","X"), pad("exits","B","RIGHTSTICK"), pad("objects","B","BACK"), pad("reviewToCursor","B","LEFTSTICK"),
    pad("settings","B","START"), pad("combatThreat","B","LEFTTRIGGER"),
    -- Backspace: walk to the cursor, after B + L3 (Home) put it on the scanner's object
    -- (2026-12-13, the player's choice). The left stick stops a walk (a11y-pad), so no stop chord.
    pad("move","B","RIGHTTRIGGER"),
    -- Delete, the quest guide: bound only while the quest helper is set to the guide ("lead").
    {id="guide",chord=M.padChord("RIGHTTRIGGER","BACK"),lead=true},
    -- End, how far is left: beside the guide, on the other trigger.
    pad("howFar","BACK","LEFTTRIGGER"),
    pad("where","BACK","A"), pad("position","BACK","B"),
    pad("combatStatus","BACK","Y","aimDetails"), pad("combatOrder","BACK","X"),
    pad("combatSummary","BACK","START"),
    pad("combatLog","BACK","LEFTSHOULDER"), pad("combatLogNewer","BACK","RIGHTSHOULDER"),
    pad("ping","BACK","RIGHTSTICK"), pad("markers","BACK","LEFTSTICK"),
    -- The key list: both triggers name the keys that matter here, B and both triggers every
    -- B and Back chord.
    pad("padHelp",nil,"TRIGGERS"), pad("padHoldHelp","B","TRIGGERS"),
    flick("FLICK_UP",0,1), flick("FLICK_UP_RIGHT",1,1), flick("FLICK_RIGHT",1,0), flick("FLICK_DOWN_RIGHT",1,-1),
    flick("FLICK_DOWN",0,-1), flick("FLICK_DOWN_LEFT",-1,-1), flick("FLICK_LEFT",-1,0), flick("FLICK_UP_LEFT",-1,1),
}
-- The "Pad layout" setting. dpad (plan 5a, variant to test): the scanner on the bare d-pad,
-- the game's short-range object cycle dropped; Jump and Sneak move under B. chords: every
-- scanner step under B, the bare d-pad stays the game's.
M.padLayouts={
    dpad={
        bare("previous","DPAD_LEFT"), bare("next","DPAD_RIGHT"),
        bare("categoryPrevious","DPAD_UP",true), bare("categoryNext","DPAD_DOWN",true),
        bare("describe","RIGHTSTICK"),
        tap("B","DPAD_UP","DPAD_UP","Jump"), tap("B","DPAD_DOWN","DPAD_DOWN","Sneak"),
        pad("subcategoryPrevious","B","DPAD_LEFT"), pad("subcategoryNext","B","DPAD_RIGHT"),
    },
    chords={
        pad("next","B","DPAD_DOWN"), pad("previous","B","DPAD_UP"),
        pad("categoryNext","B","DPAD_RIGHT"), pad("categoryPrevious","B","DPAD_LEFT"),
    },
}
function M.padFor(layout)
    local out={}
    for _,entry in ipairs(M.pad) do out[#out+1]=entry end
    for _,entry in ipairs(M.padLayouts[layout] or M.padLayouts.dpad) do out[#out+1]=entry end
    return out
end
-- What a pad button is called when the key list says it: a translation key and its English.
-- The same keys as the graph host's names for the game's prompts; the d-pad by the game's handles.
M.padNames={A={nil,"A"},B={nil,"B"},X={nil,"X"},Y={nil,"Y"},BACK={"PadView","View button"},
    START={"PadMenu","Menu button"},LEFTSTICK={"PadLeftStickPress","Left stick press"},
    RIGHTSTICK={"PadRightStickPress","Right stick press"},LEFTSHOULDER={"PadLeftBumper","Left bumper"},
    RIGHTSHOULDER={"PadRightBumper","Right bumper"},LEFTTRIGGER={"PadLeftTrigger","Left trigger"},
    RIGHTTRIGGER={"PadRightTrigger","Right trigger"},TRIGGERS={"PadBothTriggers","both triggers"},
    DPAD_UP={"ha755dcbagd81ag4c6bg8d42gf0d1adcd4654","D-pad Up"},
    DPAD_DOWN={"hce3dae4ega46cg4228ga2b5ge7e28707a870","D-pad Down"},
    DPAD_LEFT={"hb5eda3d1g2411g4e6cgbea8g05f956cf7cc4","D-pad Left"},
    DPAD_RIGHT={"h9e46d015g118bg4e9dgb762g5070150c2852","D-pad Right"}}
-- A chord's button and modifier names (SDL), the modifier nil when bare.
function M.padParts(chord)
    local button,modifier=chord%32,math.floor(chord/32)-1
    local names={}
    for name,number in pairs(M.padButtons) do names[number]=name end
    return names[button],modifier>=0 and names[modifier] or nil
end
-- Navigation settings on the pad: bare buttons stand for the keys the menu reads.
M.padMenu={DPAD_UP="UP",DPAD_DOWN="DOWN",DPAD_LEFT="LEFT",DPAD_RIGHT="RIGHT",A="RETURN",B="ESCAPE"}
function M.build(overrides)
    local result,map={},{}
    for _,entry in ipairs(M.defaults) do
        local copy={id=entry.id,label=entry.label,repeatable=entry.repeatable,held=entry.held,chords={}}
        local keys=overrides and overrides[entry.id] or entry.chords
        if type(keys)~="table" or #keys==0 then keys=entry.chords end
        for _,key in ipairs(keys) do
            if type(key)~="number" or key%1~=0 or key<0 or key>=4096 or key%512<4 or key%512>=224 or map[key] then
                return nil,"Conflicting or invalid key binding"
            end
            map[key]=copy; copy.chords[#copy.chords+1]=key
        end
        result[#result+1]=copy
    end
    return result,map
end
return M
