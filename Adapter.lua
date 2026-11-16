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
-- The realm does not change during a session, so it is read once it is available.
function A.Realm()
    if not A.realm then A.realm=NS.Logic.Clean(A.Call(GetRealmName),64) end
    return A.realm
end
function A.Scope()
    local name,realm=A.FullName("player"),A.Realm()
    return name and realm and (realm.."/"..name) or nil
end
function A.Enemy(unit)
    if not A.Public(unit) or type(unit)~="string" then return nil end
    if A.Call(UnitExists,unit)~=true or A.Call(UnitIsPlayer,unit)~=true or A.Call(UnitCanAttack,"player",unit)~=true then return nil end
    local name=A.FullName(unit); if not name then return nil end
    local guid=NS.Logic.Clean(A.Call(UnitGUID,unit),80)
    local _,class=A.Call(UnitClass,unit); class=NS.Logic.Clean(class,20)
    local level=A.Call(UnitLevel,unit); if not NS.Logic.Finite(level) or level<=0 then level=nil end
    local realm=A.Realm()
    if not realm then return nil end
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
