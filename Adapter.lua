local _, NS = ...
local A={restricted=0}; NS.Adapter=A
function A.Public(value)
    if type(issecretvalue)~="function" then return false end
    local ok,secret=pcall(issecretvalue,value); return ok and secret==false
end
function A.Call(fn,...)
    if type(fn)~="function" then return nil end
    local ok,a,b,c,d=pcall(fn,...)
    if not ok then return nil end
    if not A.Public(a) then A.restricted=A.restricted+1; return nil end
    if not A.Public(b) then b=nil end; if not A.Public(c) then c=nil end; if not A.Public(d) then d=nil end
    return a,b,c,d
end
function A.Clock() local v=A.Call(GetTime); return NS.Logic.Finite(v) and v or 0 end
function A.Epoch() local v=A.Call(GetServerTime); return NS.Logic.Finite(v) and math.floor(v) or 0 end
function A.Combat() return A.Call(InCombatLockdown)~=false end
function A.FullName(unit)
    local full=A.Call(GetUnitName,unit,true); full=NS.Logic.Clean(full)
    if full and full:find(" ",1,true) then return full end
    local first,surname=A.Call(UnitFullName,unit)
    first,surname=NS.Logic.Clean(first),NS.Logic.Clean(surname)
    if first and first:find(" ",1,true) then return first end
    if first and surname then return first.." "..surname end
    -- A partial first name cannot identify a Forever player reliably.
    return nil
end
-- The realm does not change during a session. Forever may report it as "" (hotfix): the last real
-- realm of this character is then taken from the history store (keyed by the stable player GUID), or from
-- the only saved history scope of this character name. "" is used only if nothing is known.
local function store()
    local db=type(ZenialWatchHistoryDB)=="table" and ZenialWatchHistoryDB or nil
    if db and type(db.realms)~="table" then db.realms={} end
    return db
end
-- When this character's realm memory was last needed; history pruning drops memories unused for 180 days.
function A.MarkRealmUsed(db,guid)
    local now=A.Epoch()
    if now>0 then
        if type(db.realmSeen)~="table" then db.realmSeen={} end
        db.realmSeen[guid]=now
    end
end
function A.PlayerGUID() return NS.Logic.Clean(A.Call(UnitGUID,"player"),80) end
function A.Realm()
    if A.realm then return A.realm end
    local api=NS.Logic.Clean(A.Call(GetRealmName),64)
    local guid=NS.Logic.Clean(A.Call(UnitGUID,"player"),80)
    local db=store()
    if api then
        if db and guid then db.realms[guid]=api; A.MarkRealmUsed(db,guid) end
        A.realm=api; return api
    end
    local saved=db and guid and NS.Logic.Clean(db.realms[guid],64)
    if saved then A.MarkRealmUsed(db,guid); A.realm=saved; return saved end
    local name=A.FullName("player")
    if not name then return "" end
    local found,count
    for scope in pairs(db and type(db.characters)=="table" and db.characters or {}) do
        if type(scope)=="string" then
            local realm,who=scope:match("^(.-)/(.*)$")
            if who==name and realm~="" then
                if found~=realm then found=realm; count=(count or 0)+1 end
            end
        end
    end
    -- Only a known realm is kept for the session; an empty answer is asked again (the GUID may not be ready yet).
    local realm=count==1 and found or ""
    if realm~="" then A.realm=realm end
    return realm
end
function A.Scope()
    local name=A.FullName("player")
    return name and (A.Realm().."/"..name) or nil
end
function A.Enemy(unit)
    if not A.Public(unit) or type(unit)~="string" then return nil end
    if A.Call(UnitExists,unit)~=true or A.Call(UnitIsPlayer,unit)~=true or A.Call(UnitCanAttack,"player",unit)~=true then return nil end
    local name=A.FullName(unit); if not name then return nil end
    local guid=NS.Logic.Clean(A.Call(UnitGUID,unit),80)
    local _,class=A.Call(UnitClass,unit); class=NS.Logic.Clean(class,20)
    local level=A.Call(UnitLevel,unit); if not NS.Logic.Finite(level) or level<=0 then level=nil end
    local realm=A.Realm()
    -- Full names are unique within a Forever realm; intermittent GUID secrecy must
    -- not create a second encounter for the same player.
    return {key=realm.."/"..name,guid=guid,name=name,realm=realm,class=class,level=level,unit=unit}
end
function A.Target(unit)
    -- UnitIsUnit can return false for an unavailable target token. That is not
    -- evidence that the opponent selected somebody else.
    if A.Call(UnitExists,unit.."target")~=true then return nil end
    local v=A.Call(UnitIsUnit,unit.."target","player")
    if type(v)=="boolean" then return v end
    return nil
end
function A.Race(unit) local _,race=A.Call(UnitRace,unit); return NS.Logic.Clean(race,20) end
-- nil without a guild, and for a moment until the client knows it.
function A.Guild(unit) return NS.Logic.Clean(A.Call(GetGuildInfo,unit),64) end
function A.OnTaxi() return A.Call(UnitOnTaxi,"player")==true end
-- The client's own name of a map, so a place reads the same whatever language it was reported in.
function A.MapName(mapID)
    local info=type(C_Map)=="table" and mapID and A.Call(C_Map.GetMapInfo,mapID)
    return type(info)=="table" and NS.Logic.Clean(info.name,64) or nil
end
function A.Dead(unit) return A.Call(UnitIsDeadOrGhost,unit)==true end
-- 2: within about 11 yards, 1: within about 28, 0: further away, nil: the client does not say.
function A.Range(unit)
    local close=A.Call(CheckInteractDistance,unit,2)
    if close==true then return 2 end
    local near=A.Call(CheckInteractDistance,unit,4)
    if near==true then return 1 end
    if near==false then return 0 end
    return nil
end
-- True while the nameplate stands at the left or right border of the picture, where turning away hides it.
function A.PlateAtEdge(unit)
    local get=type(C_NamePlate)=="table" and C_NamePlate.GetNamePlateForUnit
    local plate=A.Call(get,unit)
    if type(plate)~="table" or type(WorldFrame)~="table" then return false end
    local ok,share=pcall(function()
        local x,width=plate:GetCenter(),WorldFrame:GetWidth()
        local scale,world=plate:GetEffectiveScale(),WorldFrame:GetEffectiveScale()
        if not (A.Public(x) and A.Public(width) and A.Public(scale) and A.Public(world)) then return nil end
        return x*scale/(width*world)
    end)
    if not ok or not NS.Logic.Finite(share) then return false end
    return share>=0 and share<=.06 or share>=.94 and share<=1
end
function A.Facing() local v=A.Call(GetPlayerFacing); return NS.Logic.Finite(v) and v or nil end
-- Holding the left button orbits the camera without turning the character.
function A.Orbiting() return A.Call(IsMouseButtonDown,"LeftButton")==true end
-- Faster than running; an unknown speed falls back to being mounted.
function A.Fast()
    local speed=A.Call(GetUnitSpeed,"player")
    if NS.Logic.Finite(speed) then return speed>7.5 end
    return A.Call(IsMounted)==true
end
-- The spell ID of a stealth buff on a visible unit, false without one, nil when the client keeps buffs secret.
function A.StealthAura(unit)
    local get=type(C_UnitAuras)=="table" and C_UnitAuras.GetAuraDataByIndex
    if not get then return nil end
    if type(C_Secrets)=="table" and A.Call(C_Secrets.ShouldAurasBeSecret)==true then return nil end
    for i=1,40 do
        local ok,aura=pcall(get,unit,i,"HELPFUL")
        if not ok or not A.Public(aura) then return nil end
        if type(aura)~="table" then return false end
        local read,id=pcall(function() return aura.spellId end)
        if not read or not A.Public(id) then return nil end
        if NS.Logic.StealthAuras[id] then return id end
    end
    return false
end
-- How the client treats casts of a spell by other players: "never", "always" or "contextual" secret; nil if unknown.
function A.CastSecrecy(spellID)
    local value=type(C_Secrets)=="table" and A.Call(C_Secrets.GetSpellCastSecrecy,spellID)
    return value==0 and "never" or value==1 and "always" or value==2 and "contextual" or nil
end
function A.Context(db)
    local _,_,_,interface=A.Call(GetBuildInfo)
    if interface~=16001 then return false,NS.Text("Nur für WoW Forever.","WoW Forever only.") end
    if not db.enabled then return false,NS.Text("Watch ist ausgeschaltet.","Watch is disabled.") end
    local _,kind=A.Call(IsInInstance)
    if kind=="party" or kind=="raid" then return false,NS.Text("In Dungeons und Raids deaktiviert.","Disabled in dungeons and raids.") end
    local active=kind=="arena" and db.arena or kind=="pvp" and db.battleground or (kind=="none" and db.world)
    if not active then return false,NS.Text("Dieser Bereich ist ausgeschaltet oder unbekannt.","This area is disabled or unknown.") end
    -- Third value: detection is limited here, which the enemy list states in its status line.
    local limited=kind=="arena" or kind=="pvp"
    return true,limited and NS.Text("PvP: Erkennung kann eingeschränkt sein.","PvP: detection may be restricted.") or NS.Text("Sucht nach erreichbaren Gegnern.","Looking for accessible enemies."),limited
end
-- With "always show nameplates" off the client shows them only in combat, which leaves next to
-- nothing to read. A client without that setting answers nil and is not reported as off.
function A.Nameplates()
    return A.Call(GetCVarBool,"nameplateShowEnemies")==true and A.Call(GetCVarBool,"nameplateShowAll")~=false
end
-- Nameplates are the earliest source this addon has, so their range decides how soon an enemy shows up.
A.MaxNameplateRange=60
function A.NameplateRange()
    local getter=type(C_CVar)=="table" and C_CVar.GetCVar or GetCVar
    return tonumber((A.Call(getter,"nameplateMaxDistance")))
end
function A.RaiseNameplateRange()
    if A.Combat() or type(SetCVar)~="function" then return false end
    return pcall(SetCVar,"nameplateMaxDistance",A.MaxNameplateRange)
end
function A.EnableNameplates()
    if A.Combat() then return false end
    if type(SetCVar)~="function" then return false end
    local done=pcall(SetCVar,"nameplateShowEnemies",1)
    if A.Call(GetCVarBool,"nameplateShowAll")==false then done=pcall(SetCVar,"nameplateShowAll",1) and done end
    return done
end
