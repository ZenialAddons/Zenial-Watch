local _, NS = ...
local L = {}; NS.Logic = L
local defaults = {
    schema=1, enabled=true, world=true, battleground=false, arena=false,
    targetEnabled=true, stealthEnabled=true, rogue=true, druid=true, nightelf=true, stealthGuess=true,
    targetCombat=false, stealthCombat=true, targetGraphics=true, stealthGraphics=true,
    targetSound=true, stealthSound=true, targetChat=false, stealthChat=false, groupNotify="off",
    repeatSeconds=10, duration=4, soundPause=1, targetChannel="Master", stealthChannel="Master",
    targetSoundID="target", stealthSoundID="stealth", customSounds={}, customSoundNextID=1,
    separate=false, x=0, y=180, targetX=0, targetY=180, stealthX=0, stealthY=240,
    bannerScale=1, font="standard", fontSize=20,
    targetColor={1,.61,.27}, stealthColor={.73,.50,1},
    listMode="auto", listRows=8, listWidth=340, listScale=1, listHold=60,
    listAnchor="TOPRIGHT", listX=-20, listY=-220, locked=true, listLocked=false, historyEnabled=true, rivalList=true,
    rivalNemesis=true, rivalRival=true, rivalRevenge=true, rivalBounty=true, rivalSound=true, rivalSoundID="rival", rivalChannel="Master",
    guildAlert=true, guildSound=true, guildSoundID="guild", guildChannel="Master", listGuild=true,
    arrivalSound=false, arrivalSoundID="arrival", arrivalChannel="Master", flightMute=true,
}
L.Defaults = defaults
L.Bounds = {repeatSeconds={0,60},duration={1,15},soundPause={0,10},
    bannerScale={.6,2},fontSize={12,36},listRows={3,20},listWidth={260,600},
    listScale={.6,2},listHold={0,300},x={-2500,2500},y={-1500,1500},
    targetX={-2500,2500},targetY={-1500,1500},stealthX={-2500,2500},stealthY={-1500,1500},
    listX={-4000,4000},listY={-1500,1500},customSoundNextID={1,1000000}}
local choices={font={standard=true,comic=true,epic=true,heavy=true},listMode={auto=true,always=true,manual=true},
    targetChannel={Master=true,SFX=true,Dialog=true},stealthChannel={Master=true,SFX=true,Dialog=true},
    rivalChannel={Master=true,SFX=true,Dialog=true},
    guildChannel={Master=true,SFX=true,Dialog=true},arrivalChannel={Master=true,SFX=true,Dialog=true},
    groupNotify={off=true,seen=true,target=true},
    -- CENTER is the saved form before 0.2.0; the display converts it to TOPLEFT.
    listAnchor={CENTER=true,TOPRIGHT=true,TOPLEFT=true}}
function L.Copy(value)
    if type(value) ~= "table" then return value end
    local result={}; for k,v in pairs(value) do result[k]=L.Copy(v) end; return result
end
function L.Finite(value) return type(value)=="number" and value==value and value~=math.huge and value~=-math.huge end
function L.Clean(value, limit)
    if type(value)~="string" then return nil end
    value=value:gsub("|",""):gsub("[%c]"," "):match("^%s*(.-)%s*$")
    return value~="" and value:sub(1,limit or 100) or nil
end
-- Position and height of the standalone settings window; nil until the user moves or resizes it.
local function window(raw)
    if type(raw)~="table" then return nil end
    local out={}
    if L.Finite(raw.x) and L.Finite(raw.y) then
        out.x=math.max(-4000,math.min(4000,raw.x)); out.y=math.max(-2500,math.min(2500,raw.y))
    end
    if L.Finite(raw.height) then out.height=math.max(420,math.min(2000,raw.height)) end
    return next(out) and out or nil
end
function L.Sanitize(raw)
    raw=type(raw)=="table" and raw or {}; local out={}
    for k,v in pairs(defaults) do
        local input=raw[k]
        if type(v)=="boolean" then out[k]=type(input)=="boolean" and input or (type(input)~="boolean" and v)
        elseif L.Bounds[k] then local b=L.Bounds[k]; out[k]=L.Finite(input) and math.max(b[1],math.min(b[2],input)) or v
        elseif choices[k] then out[k]=choices[k][input or ""] and input or v
        elseif k=="customSounds" then out[k]=NS.Sounds and NS.Sounds.SanitizeCustom(input) or {}
        elseif type(v)=="table" then
            out[k]={}; for i=1,3 do local c=type(input)=="table" and input[i]; out[k][i]=L.Finite(c) and math.max(0,math.min(1,c)) or v[i] end
        elseif type(v)=="string" then out[k]=L.Clean(input,160) or v
        else out[k]=v end
    end
    out.listRows=math.floor(out.listRows); out.fontSize=math.floor(out.fontSize)
    out.schema=1; out.setup=type(raw.setup)=="table" and raw.setup or nil
    out.window=window(raw.window)
    return out
end
function L.Target(state, observed, combat, db, now)
    local event, alert=false,false
    state.target=observed -- nil means unknown; never turns a confirmed true into false.
    if observed~=nil then
        if observed and state.confirmed~=true then event=true; state.pending=true end
        if not observed then state.pending=false end
        state.confirmed=observed
    end
    if observed==true and state.pending then
        if not db.targetEnabled then state.pending=false
        elseif not combat or db.targetCombat then
            state.pending=false
            if not state.lastAlert or now-state.lastAlert>=db.repeatSeconds then state.lastAlert=now; alert=true end
        end
    end
    return event,alert
end
L.Spells={ [1784]="stealth",[1785]="stealth",[1786]="stealth",[1787]="stealth",
    [1856]="vanish",[1857]="vanish",[26889]="vanish",
    [5215]="prowl",[6783]="prowl",[9913]="prowl",[20580]="shadowmeld" }
-- Buffs that hide a player (build 1.60.1.71542, aura type 16). Vanish casts 1856/1857 leave the buffs 11327/11329.
L.StealthAuras={ [1784]=true,[1785]=true,[1786]=true,[1787]=true,[11327]=true,[11329]=true,
    [5215]=true,[6783]=true,[9913]=true,[20580]=true }
function L.SpellAllowed(spell, db)
    return spell=="prowl" and db.druid or ((spell=="stealth" or spell=="vanish") and db.rogue)
        or (spell=="shadowmeld" and db.nightelf) or false
end
-- Who can hide at all, and whether the settings want alerts for him.
function L.CanHide(enemy) return enemy.class=="ROGUE" or enemy.class=="DRUID" or enemy.race=="NightElf" end
function L.HideAllowed(enemy, db)
    return enemy.class=="ROGUE" and db.rogue or enemy.class=="DRUID" and db.druid
        or enemy.race=="NightElf" and db.nightelf or false
end
-- The game keeps the casts of other players secret, so most stealths can only be concluded: an enemy who can
-- hide loses his nameplate and every other token at once although he was alive and close.
-- `t` is what the last sightings showed, `c` the circumstances of the loss.
L.HideRange={close=2,near=1,far=0}
function L.HideGuess(t, c)
    if t.dead or not t.seenAt or t.plateAt~=t.seenAt then return false end
    -- My own target survives turning the camera and leaving nameplate range; losing it with the nameplate says enough.
    if t.mineAt==t.seenAt then return true end
    -- The nameplate also goes when he leaves the picture: camera turned, plate at the edge, several plates at once, riding past.
    if c.turned or c.fast or t.edge or c.plates>2 then return false end
    if t.range==L.HideRange.far then return false end
    if t.range==L.HideRange.close then return true end
    if t.onMeAt and t.seenAt-t.onMeAt<=1.5 then return true end
    -- A cast of unknown kind right before the loss, within 28 yards.
    return t.range==L.HideRange.near and t.castAt~=nil and math.abs(c.lostAt-t.castAt)<=.6
end
-- No unit token shows a player who stands behind the camera, so losing the token says little about
-- where he is. For this long he counts as out of sight, after that as a past observation.
L.NearSeconds=30
function L.Present(enemy, now)
    return enemy.visible==true or now-enemy.lastSeen<=L.NearSeconds
end
function L.Rows(enemies, now, hold)
    local out={}
    for _,v in pairs(enemies) do
        if not v.ignored and (v.visible or now-v.lastSeen<=hold) then out[#out+1]=v end
    end
    local function rank(v)
        if not L.Present(v,now) then return 4 end
        if v.visible and v.target==true then return 1 end
        if v.stealthAt and now-v.stealthAt<=10 then return 2 end
        return 3
    end
    -- The scan stores the mark on the record; nemesis, bounty, rival, then everyone else.
    local order={nemesis=1,bounty=2,rival=3}
    local function markOrder(v) return order[v.mark or ""] or 4 end
    table.sort(out,function(a,b)
        local x,y=rank(a),rank(b); if x~=y then return x<y end
        local m,o=markOrder(a),markOrder(b); if m~=o then return m<o end
        if a.lastSeen~=b.lastSeen then return a.lastSeen>b.lastSeen end
        return a.name<b.name
    end)
    return out
end
function L.Banners(entries, event, now, duration)
    local out={}
    for _,v in ipairs(entries) do if v.expires>now then out[#out+1]=v end end
    event=L.Copy(event); event.expires=now+duration; event.priority=event.kind=="stealth" and 3 or event.kind=="target" and 2 or 1
    -- A nemesis, bounty or rival stands above same-kind banners of unknown enemies.
    if event.kind~="rival" and (event.mark=="nemesis" or event.mark=="bounty" or event.mark=="rival") then event.priority=event.priority+.5 end
    out[#out+1]=event
    table.sort(out,function(a,b) if a.priority~=b.priority then return a.priority>b.priority end return a.expires>b.expires end)
    -- Bound summaries as well as visible rows during an extreme event burst.
    while #out>100 do table.remove(out) end
    return out
end
