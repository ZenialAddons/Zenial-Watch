local addonName, NS = ...
local A, L, H, D, S = NS.Adapter, NS.Logic, NS.History, NS.Display, NS.Share

local App = {enemies = {}, targetStates = {}, bindings = {}, casts = {}, plates = {}, group = {}, status = "", active = false,
    limited = false, counts = {target = 0, stealth = 0}, views = {}, historyVersion = 0}
NS.App = App

-- Unit tokens that can show an enemy player. Nameplate tokens are followed through their events;
-- a sweep over all of them every few seconds covers reloads and missed events.
-- The "…target" tokens reach enemies without a nameplate, for example behind the camera.
local FIXED = {"target", "focus", "mouseover", "targettarget", "focustarget", "pettarget",
    "arena1", "arena2", "arena3", "arena4", "arena5"}
local FIXED_SET = {}
for _, unit in ipairs(FIXED) do FIXED_SET[unit] = true end
local PLATES = {}
for i = 1, 40 do PLATES[i] = "nameplate" .. i end
-- What group members aim at: member token -> its target token.
local GROUP = {}
for i = 1, 4 do GROUP["party" .. i] = "party" .. i .. "target" end
for i = 1, 40 do GROUP["raid" .. i] = "raid" .. i .. "target" end
local SWEEP_SECONDS = 2
-- A cast can arrive after its nameplate is gone; for this long the token still stands for its last enemy.
local GONE_SECONDS = 1.5
-- Unit events only mark the picture as outdated; the next frame scans once for any number of them,
-- and never sooner than this after the previous scan, so a burst of events costs one scan.
local EVENT_SCAN_GAP = .1
local sinceScan = 0

function App:Changed()
    local setup = self.db.setup
    self.db = L.Sanitize(self.db); self.db.setup = setup; ZenialWatchDB = self.db
    self:Scan(true)
    D.Refresh(); NS.SettingsUI.Refresh()
end

-- Reports an occurrence to ZENIAL Community when it is loaded; stays silent without it, with another API
-- version, or when Emit fails. Community is looked up at the moment of sending (no load-order dependency).
function App:Report(eventType, payload)
    local community = _G.ZenialCommunity
    local events = type(community) == "table" and community.Events
    if type(events) ~= "table" or events.API_VERSION ~= 1 or type(events.Emit) ~= "function" then return false end
    local ok, accepted = pcall(events.Emit, "watch", eventType, payload)
    return ok and accepted == true
end

-- Who aimed or hid: the GUID only separates repeats in Community and is never sent on.
function App:ReportEnemy(eventType, enemy, payload)
    payload.class = enemy.class
    payload.enemyGuid = enemy.guid or enemy.key
    return self:Report(eventType, payload)
end

function App:Event(kind, enemy, spell, alert, spellID)
    local e = {kind = kind, spell = spell, name = enemy.name, class = enemy.class, level = enemy.level,
        combat = A.Combat(), zone = L.Clean(A.Call(GetZoneText)) or "",
        -- Only the banner reads these two; the history copies fixed fields.
        mark = NS.Rivalry.Mark(enemy), balance = NS.Rivalry.Balance(enemy)}
    self.counts[kind] = self.counts[kind] + 1
    if self.db.historyEnabled then
        H.Record(self.history, A.Scope(), e, A.Epoch())
        self.historyVersion = self.historyVersion + 1
    end
    if alert then self:Alert(e) end
    if kind == "target" then
        -- The catalog knows only nemesis and rival here; a revenge mark is none.
        local mark = (e.mark == "nemesis" or e.mark == "rival") and e.mark or "none"
        self:ReportEnemy("watch.enemy_targets_me", enemy, {level = enemy.level or 0, mark = mark})
    elseif kind == "stealth" then
        self:ReportEnemy("watch.stealth_detected", enemy, {spell = spellID})
    end
end

function App:Alert(e)
    local db = self.db
    -- The rival alert has no graphics switch of its own: its three kinds are the switches.
    if e.kind == "rival" or db[e.kind .. "Graphics"] then D.Show(e, db) end
    NS.Sounds.Play(db, e.kind, A.Clock(), false)
    if db[e.kind .. "Chat"] and DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffcc44ZENIAL Watch|r · " .. NS.EventText(e))
    end
end

function App:Sweep(now)
    for i = 1, #PLATES do
        local unit = PLATES[i]
        self.plates[unit] = A.Call(UnitExists, unit) == true or nil
    end
    for _, unit in pairs(GROUP) do
        self.group[unit] = A.Call(UnitExists, unit) == true or nil
    end
    self.sweptAt = now
end

-- Reads one unit token into this scan's samples; several tokens of one player merge by key.
function App:Sample(unit, now, visited, samples)
    if visited[unit] then return end
    visited[unit] = true
    local info = A.Enemy(unit)
    local binding = self.bindings[unit]
    if not info then
        if binding and not binding.removedAt then binding.removedAt = now end
        return
    end
    if binding then
        binding.key, binding.lastValid, binding.info, binding.removedAt = info.key, now, info, nil
    else
        self.bindings[unit] = {key = info.key, lastValid = now, info = info}
    end
    local sample = samples[info.key]
    if not sample then sample = {info = info}; samples[info.key] = sample end
    local targeting = A.Target(unit)
    if targeting == true then sample.target = true
    elseif targeting == false and sample.target ~= true then sample.target = false end
end

-- `quiet`: the caller refreshes the display itself (it refreshes more than the list).
function App:Scan(quiet)
    if not self.db then return end
    App.scanPending, sinceScan = false, 0
    local active, status, limited = A.Context(self.db)
    local changed = active ~= self.active or status ~= self.status
    self.active, self.status, self.limited = active, status, limited == true
    if not active then
        if next(self.enemies) or next(self.bindings) or next(self.casts) then
            self.enemies, self.bindings, self.casts, self.group = {}, {}, {}, {}
            changed = true
        end
        -- Nothing to track here: the display only needs to hear about the transition.
        if changed and not quiet then D.RefreshList(); NS.SettingsUI.RefreshData() end
        return
    end
    local now, combat = A.Clock(), A.Combat()
    if self.sweepAlways or not self.sweptAt or now - self.sweptAt >= SWEEP_SECONDS then self:Sweep(now) end
    local visited, samples = {}, {}
    for i = 1, #FIXED do self:Sample(FIXED[i], now, visited, samples) end
    -- Sample only updates existing entries here, so the traversal stays valid.
    for unit, binding in pairs(self.bindings) do
        if not binding.removedAt then self:Sample(unit, now, visited, samples) end
    end
    for unit in pairs(self.plates) do self:Sample(unit, now, visited, samples) end
    for unit in pairs(self.group) do self:Sample(unit, now, visited, samples) end

    for _, e in pairs(self.enemies) do e.visible = false; e.unit = nil; e.target = nil end
    for key, sample in pairs(samples) do
        -- List retention does not rearm targeting. Keep the tiny confirmed state
        -- for this login even after an enemy's grey list row expires.
        local e = self.enemies[key] or L.Copy(self.targetStates[key]) or {}
        self.enemies[key] = e
        -- Class and level a group member reported give way to what this client reads.
        if e.borrowed then e.class, e.level, e.borrowed = nil, nil, nil end
        for k, v in pairs(sample.info) do e[k] = v end
        local fresh = not e.ownSeen or now - e.ownSeen > L.NearSeconds
        e.visible = true; e.lastSeen = now; e.ownSeen = now
        if fresh then e.rivalFresh = true end
        NS.Rivalry.RefreshOne(e)
        -- Unseen for longer than NearSeconds, the enemy counts as new again: his targeting warns once more.
        -- Short token gaps stay protected, and the stamp survives list expiry in targetStates.
        if not e.targetSeen or now - e.targetSeen > L.NearSeconds then e.confirmed, e.pending = nil, nil end
        e.targetSeen = now
        local record, alert = L.Target(e, sample.target, combat, self.db, now)
        S.Notify(e, fresh, record, sample.target == true, now)
        self.targetStates[key] = {confirmed = e.confirmed, pending = e.pending, lastAlert = e.lastAlert, targetSeen = e.targetSeen}
        if record then self:Event("target", e, nil, alert)
        elseif alert then
            self:Alert({kind = "target", name = e.name, class = e.class,
                mark = NS.Rivalry.Mark(e), balance = NS.Rivalry.Balance(e)})
        end
    end
    for key, e in pairs(self.enemies) do
        if not e.visible and now - e.lastSeen > self.db.listHold then self.enemies[key] = nil end
    end
    for unit, b in pairs(self.bindings) do
        if b.removedAt and now - b.removedAt > GONE_SECONDS then self.bindings[unit] = nil end
    end
    for key, t in pairs(self.casts) do
        if now - t > 2 then self.casts[key] = nil end
    end
    NS.Rivalry.Refresh(self.enemies)
    NS.Rivalry.Alerts(self, now, combat)
    S.Tick(now)
    if not quiet then D.RefreshList(); NS.SettingsUI.RefreshData() end
end

function App:Cast(unit, castGUID, spellID)
    -- Every spell cast near the player arrives here; the spell table rejects almost all of them first.
    if not self.db or not A.Public(spellID) or type(spellID) ~= "number" then return end
    local spell = L.Spells[spellID]
    if not spell or not A.Public(unit) or type(unit) ~= "string" or not A.Context(self.db) then return end
    local now = A.Clock()
    local info = A.Enemy(unit)
    if not info then
        local b = self.bindings[unit]
        -- A public existing but unreadable/friendly unit is not the old disappeared enemy.
        if A.Call(UnitExists, unit) ~= false or not b or now - b.lastValid > GONE_SECONDS then return end
        info = b.info
    end
    local binding = self.bindings[unit]
    if binding and binding.key ~= info.key then self.bindings[unit] = nil end
    local stamp = info.key .. ":" .. spellID
    if self.casts[stamp] and now - self.casts[stamp] < .5 then return end
    if A.Public(castGUID) and type(castGUID) == "string" and castGUID ~= "" then
        local key = info.key .. ":" .. castGUID
        if self.casts[key] then return end
        self.casts[key] = now
    end
    self.casts[stamp] = now
    local e = self.enemies[info.key] or L.Copy(info)
    self.enemies[info.key] = e
    if e.borrowed then e.class, e.level, e.borrowed = info.class, info.level, nil end
    NS.Rivalry.RefreshOne(e)
    e.lastSeen = e.lastSeen or now; e.stealthAt = now; e.spell = spell
    if A.Enemy(unit) then e.visible = true; e.unit = unit; e.lastSeen = now end
    self:Event("stealth", e, spell,
        self.db.stealthEnabled and L.SpellAllowed(spell, self.db) and (not A.Combat() or self.db.stealthCombat), spellID)
    D.RefreshList(); NS.SettingsUI.RefreshData()
end

function App:Initialize()
    if self.db then return end
    local fresh = type(ZenialWatchDB) ~= "table" or next(ZenialWatchDB) == nil
    self.db = L.Sanitize(ZenialWatchDB); ZenialWatchDB = self.db
    self.history = type(ZenialWatchHistoryDB) == "table" and ZenialWatchHistoryDB or {}
    ZenialWatchHistoryDB = self.history
    -- Age and size limits are enforced here and at logout; recording keeps the size limit in between.
    H.Prune(self.history, A.Epoch(), A.Scope(), A.PlayerGUID())
    self.historyVersion = self.historyVersion + 1
    D.Initialize(); S.Initialize(); NS.Setup.Initialize(fresh)
    self:Scan(true); D.Refresh()
end

local driver = CreateFrame("Frame")
NS.Driver = driver
local events = {"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
    "UNIT_TARGET", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "CVAR_UPDATE", "PLAYER_LOGOUT",
    "CHAT_MSG_ADDON"}
App.missingEvents = {}
for _, event in ipairs(events) do
    if not pcall(driver.RegisterEvent, driver, event) then
        App.missingEvents[#App.missingEvents + 1] = event
        -- Without the nameplate events every scan has to look at all nameplate tokens.
        if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then App.sweepAlways = true end
    end
end

local function unitToken(value)
    return A.Public(value) and type(value) == "string" and value or nil
end

-- Settings and wizard show combat- and CVar-dependent controls.
local function refreshControls()
    NS.SettingsUI.Refresh()
    local wizard = NS.Setup.wizard
    if wizard and wizard.frame and wizard.frame:IsShown() then wizard:Changed() end
end

local handlers = {}
function handlers.UNIT_SPELLCAST_SUCCEEDED(...) App:Cast(...) end
function handlers.CHAT_MSG_ADDON(...) S.Receive(...) end
function handlers.NAME_PLATE_UNIT_ADDED(first)
    local unit = unitToken(first)
    if unit then App.plates[unit] = true; App.bindings[unit] = nil end
    App.scanPending = true
end
function handlers.NAME_PLATE_UNIT_REMOVED(first)
    local unit = unitToken(first)
    if unit then
        App.plates[unit] = nil
        if App.bindings[unit] then App.bindings[unit].removedAt = A.Clock() end
    end
    App.scanPending = true
end
function handlers.UNIT_TARGET(first)
    -- Fires for every unit the client knows; only tokens Watch reads can change its picture.
    -- Anything it misses is picked up by the next periodic scan.
    local unit = unitToken(first)
    if not unit then return end
    -- A group member's new target is read by the next periodic scan; raids change targets constantly.
    local aim = GROUP[unit]
    if aim then App.group[aim] = true end
    if FIXED_SET[unit] or App.bindings[unit] or App.plates[unit] then App.scanPending = true end
end
function handlers.PLAYER_TARGET_CHANGED() App.scanPending = true end
handlers.PLAYER_FOCUS_CHANGED = handlers.PLAYER_TARGET_CHANGED
handlers.UPDATE_MOUSEOVER_UNIT = handlers.PLAYER_TARGET_CHANGED
function handlers.PLAYER_ENTERING_WORLD()
    App.sweptAt = nil
    App:Scan(true); D.Refresh()
end
handlers.ZONE_CHANGED_NEW_AREA = handlers.PLAYER_ENTERING_WORLD
function handlers.PLAYER_REGEN_DISABLED()
    D.EndPlacement()
    -- A drag or resize in progress ends here, so the click areas can still be bound for this fight.
    D.EndDrag(); D.EndSize()
    App:Scan(true); D.Refresh(); refreshControls()
end
function handlers.PLAYER_REGEN_ENABLED()
    App:Scan(true); D.Refresh(); refreshControls()
end
handlers.CVAR_UPDATE = handlers.PLAYER_REGEN_ENABLED
function handlers.PLAYER_LOGOUT() H.Prune(App.history, A.Epoch(), A.Scope(), A.PlayerGUID()) end

driver:SetScript("OnEvent", function(_, event, ...)
    local first = ...
    if event == "ADDON_LOADED" then
        if first == addonName then App:Initialize() end
    elseif event == "PLAYER_LOGIN" then
        App:Initialize(); NS.Setup.Schedule()
    elseif App.db then
        local handler = handlers[event]
        if handler then handler(...) end
    end
end)

local elapsed = 0
driver:SetScript("OnUpdate", function(_, dt)
    if not App.db then return end
    elapsed, sinceScan = elapsed + dt, sinceScan + dt
    if elapsed < .25 then
        if App.scanPending and sinceScan >= EVENT_SCAN_GAP then App:Scan() end
        return
    end
    elapsed = 0
    App:Scan(); D.UpdateBanners()
end)

SLASH_ZENIALWATCH1 = "/zwatch"
SlashCmdList.ZENIALWATCH = function(command)
    if not App.db then return end
    command = (command or ""):match("^%s*(.-)%s*$"):lower()
    if command == "config" then NS.Setup.Open()
    elseif command == "test" then D.Preview(App.db, "target"); D.Preview(App.db, "stealth")
    elseif command == "unlock" or command == "lock" then App.db.locked = command == "lock"; App:Changed()
    elseif command == "list" then D.manual = not D.manual; D.RefreshList()
    elseif command == "debug" then NS.SettingsUI.Open("diagnostics")
    else NS.SettingsUI.Toggle() end
end

-- Read-only query for other addons: how this client knows a player by full name.
-- Returns "visible" | "shared" (only the group saw him) | "near" | "past", and the seconds since; nil if unknown.
local function sighting(name)
    if type(name) ~= "string" or not App.db or not App.active then return nil end
    local wanted, now = name:lower(), A.Clock()
    for _, e in pairs(App.enemies) do
        if type(e.name) == "string" and e.name:lower() == wanted then
            if e.visible then return "visible", 0 end
            local age = math.floor(now - e.lastSeen)
            if e.sharedAt == e.lastSeen then return "shared", age end
            return L.Present(e, now) and "near" or "past", age
        end
    end
end
_G.ZenialWatchAPI = {version = 1, Sighting = function(name)
    local ok, state, age = pcall(sighting, name)
    if ok then return state, age end
end}

_G.ZenialAddonPanels = _G.ZenialAddonPanels or {}
_G.ZenialAddonPanels.ZenialWatch = {apiVersion = 1, CreatePanel = function(parent)
    local view = NS.SettingsUI.Create(parent, true)
    return view.frame, function() view:Refresh() end
end}
