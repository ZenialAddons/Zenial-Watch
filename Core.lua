local addonName,NS=...
local A,L,H,D=NS.Adapter,NS.Logic,NS.History,NS.Display
local App={enemies={},targetStates={},bindings={},casts={},status="",active=false,counts={target=0,stealth=0},views={}}
NS.App=App
function App:Changed()
    local setup=self.db.setup
    self.db=L.Sanitize(self.db); self.db.setup=setup; ZenialWatchDB=self.db
    self:Scan(); D.Refresh(); NS.SettingsUI.Refresh()
end
function App:Event(kind,enemy,spell,alert)
    local e={kind=kind,spell=spell,name=enemy.name,class=enemy.class,level=enemy.level,
        combat=A.Combat(),zone=L.Clean(A.Call(GetZoneText)) or ""}
    self.counts[kind]=self.counts[kind]+1
    if self.db.historyEnabled then H.Record(self.history,A.Scope(),e,A.Epoch()) end
    if alert then self:Alert(e) end
end
function App:Alert(e)
    local db=self.db
    if db[e.kind.."Graphics"] then D.Show(e,db) end
    NS.Sounds.Play(db,e.kind,A.Clock(),false)
    if db[e.kind.."Chat"] and DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffcc44ZENIAL Watch|r · "..NS.EventText(e)) end
end
function App:Tokens()
    local out={"target","focus","mouseover"}
    for i=1,5 do out[#out+1]="arena"..i end
    for unit,binding in pairs(self.bindings) do if not binding.removedAt then out[#out+1]=unit end end
    -- Rebuild nameplates after reloads and missed add events without inspecting frame tables.
    for i=1,40 do local unit="nameplate"..i; if A.Call(UnitExists,unit)==true then out[#out+1]=unit end end
    return out
end
function App:Scan()
    if not self.db then return end
    local active,status=A.Context(self.db)
    self.active,self.status=active,status
    if not active then self.enemies={}; self.bindings={}; self.casts={}; D.RefreshList(); return end
    local now,combat=A.Clock(),A.Combat(); local samples,visited={},{}
    for _,unit in ipairs(self:Tokens()) do if not visited[unit] then
        visited[unit]=true
        local info=A.Enemy(unit)
        if info then
            self.bindings[unit]={key=info.key,lastValid=now,info=info}
            local sample=samples[info.key]
            if not sample then sample={info=info}; samples[info.key]=sample end
            local targeting=A.Target(unit)
            if targeting==true then sample.target=true elseif targeting==false and sample.target~=true then sample.target=false end
        else
            local b=self.bindings[unit]
            if b and not b.removedAt then b.removedAt=now end
        end
    end end
    for key,e in pairs(self.enemies) do e.visible=false; e.unit=nil; e.target=nil end
    for key,sample in pairs(samples) do
        -- List retention does not rearm targeting. Keep the tiny confirmed state
        -- for this login even after an enemy's grey list row expires.
        local e=self.enemies[key] or L.Copy(self.targetStates[key]) or {}; self.enemies[key]=e
        for k,v in pairs(sample.info) do e[k]=v end
        e.visible=true; e.lastSeen=now
        local record,alert=L.Target(e,sample.target,combat,self.db,now)
        self.targetStates[key]={confirmed=e.confirmed,pending=e.pending,lastAlert=e.lastAlert}
        if record then self:Event("target",e,nil,alert)
        elseif alert then self:Alert({kind="target",name=e.name,class=e.class}) end
    end
    for key,e in pairs(self.enemies) do if not e.visible and now-e.lastSeen>self.db.listHold then self.enemies[key]=nil end end
    for unit,b in pairs(self.bindings) do if b.removedAt and now-b.removedAt>1 then self.bindings[unit]=nil end end
    for key,t in pairs(self.casts) do if now-t>2 then self.casts[key]=nil end end
    if not self.prunedAt or now-self.prunedAt>60 then H.Prune(self.history,A.Epoch()); self.prunedAt=now end
    D.RefreshList(); NS.SettingsUI.RefreshData()
end
function App:Cast(unit,castGUID,spellID)
    if not self.db or not A.Public(unit) or type(unit)~="string" or not A.Public(spellID) or type(spellID)~="number" then return end
    local spell=L.Spells[spellID]; if not spell or not A.Context(self.db) then return end
    local now=A.Clock(); local info=A.Enemy(unit)
    if not info then
        local b=self.bindings[unit]
        -- A public existing but unreadable/friendly unit is not the old disappeared enemy.
        if A.Call(UnitExists,unit)~=false or not b or now-b.lastValid>.25 then return end
        info=b.info
    end
    local binding=self.bindings[unit]
    if binding and binding.key~=info.key then self.bindings[unit]=nil end
    local stamp=info.key..":"..spellID
    if self.casts[stamp] and now-self.casts[stamp]<.5 then return end
    if A.Public(castGUID) and type(castGUID)=="string" and castGUID~="" then
        local key=info.key..":"..castGUID
        if self.casts[key] then return end; self.casts[key]=now
    end
    self.casts[stamp]=now
    local e=self.enemies[info.key] or L.Copy(info); self.enemies[info.key]=e
    e.lastSeen=e.lastSeen or now; e.stealthAt=now; e.spell=spell
    if A.Enemy(unit) then e.visible=true; e.unit=unit; e.lastSeen=now end
    self:Event("stealth",e,spell,self.db.stealthEnabled and L.SpellAllowed(spell,self.db) and (not A.Combat() or self.db.stealthCombat))
    D.RefreshList(); NS.SettingsUI.RefreshData()
end
function App:Initialize()
    if self.db then return end
    local fresh=type(ZenialWatchDB)~="table" or next(ZenialWatchDB)==nil
    self.db=L.Sanitize(ZenialWatchDB); ZenialWatchDB=self.db
    self.history=type(ZenialWatchHistoryDB)=="table" and ZenialWatchHistoryDB or {}
    ZenialWatchHistoryDB=self.history; H.Prune(self.history,A.Epoch())
    D.Initialize(); NS.Setup.Initialize(fresh)
    self:Scan(); D.Refresh()
end
local driver=CreateFrame("Frame"); NS.Driver=driver
local events={"ADDON_LOADED","PLAYER_LOGIN","PLAYER_ENTERING_WORLD","ZONE_CHANGED_NEW_AREA","PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED","UPDATE_MOUSEOVER_UNIT","NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED",
    "UNIT_TARGET","UNIT_SPELLCAST_SUCCEEDED","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED","CVAR_UPDATE","PLAYER_LOGOUT"}
App.missingEvents={}
for _,event in ipairs(events) do if not pcall(driver.RegisterEvent,driver,event) then App.missingEvents[#App.missingEvents+1]=event end end
driver:SetScript("OnEvent",function(_,event,...)
    local first=...
    if event=="ADDON_LOADED" and first==addonName then App:Initialize()
    elseif event=="PLAYER_LOGIN" then App:Initialize(); NS.Setup.Schedule()
    elseif App.db then
        if event=="PLAYER_REGEN_DISABLED" then D.EndPlacement() end
        if event=="UNIT_SPELLCAST_SUCCEEDED" then App:Cast(...)
        elseif event=="NAME_PLATE_UNIT_ADDED" then
            if A.Public(first) and type(first)=="string" then App.bindings[first]=nil end; App:Scan()
        elseif event=="NAME_PLATE_UNIT_REMOVED" then
            if A.Public(first) and type(first)=="string" and App.bindings[first] then App.bindings[first].removedAt=A.Clock() end
            App:Scan()
        elseif event=="PLAYER_LOGOUT" then H.Prune(App.history,A.Epoch())
        else
            App:Scan(); D.Refresh()
            if event=="CVAR_UPDATE" or event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_REGEN_DISABLED" then
                NS.SettingsUI.Refresh()
                local wizard=NS.Setup.wizard
                if wizard and wizard.frame and wizard.frame:IsShown() then wizard:Changed() end
            end
        end
    end
end)
local elapsed=0
driver:SetScript("OnUpdate",function(_,dt)
    if not App.db then return end
    elapsed=elapsed+dt; if elapsed<.25 then return end; elapsed=0
    App:Scan(); D.UpdateBanners()
end)
SLASH_ZENIALWATCH1="/zwatch"
SlashCmdList.ZENIALWATCH=function(command)
    if not App.db then return end
    command=(command or ""):match("^%s*(.-)%s*$"):lower()
    if command=="config" then NS.Setup.Open()
    elseif command=="test" then D.Preview(App.db,"target"); D.Preview(App.db,"stealth")
    elseif command=="unlock" or command=="lock" then App.db.locked=command=="lock"; App:Changed()
    elseif command=="list" then D.manual=not D.manual; D.RefreshList()
    elseif command=="debug" then NS.SettingsUI.Open("diagnostics")
    else NS.SettingsUI.Toggle() end
end
_G.ZenialAddonPanels=_G.ZenialAddonPanels or {}
_G.ZenialAddonPanels.ZenialWatch={apiVersion=1,CreatePanel=function(parent)
    local view=NS.SettingsUI.Create(parent,true); return view.frame,function()view:Refresh()end
end}
