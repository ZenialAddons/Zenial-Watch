local _, NS = ...
local L, tr = NS.Logic, NS.Text

-- Private PvP history from the optional ZenialCommunity addon (module Rivalry). Watch only reads it:
-- the answer is kept on the enemy record for this session and is never saved, shared or written to chat.
local R = {}
NS.Rivalry = R

local function api()
    local community = _G.ZenialCommunity
    local rivalry = type(community) == "table" and community.Rivalry
    if type(rivalry) == "table" and type(rivalry.Standing) == "function" then return rivalry, community end
end

function R.Available() return api() ~= nil end

local function count(value)
    return L.Finite(value) and value >= 0 and math.floor(value) or nil
end

-- The standing as this addon uses it, or nil when the answer is not what the interface promises.
local function clean(raw)
    if type(raw) ~= "table" then return nil end
    local key, kills, deaths, assists = raw.key, count(raw.kills), count(raw.deaths), count(raw.assists)
    if type(key) ~= "string" or key == "" or not kills or not deaths or not assists then return nil end
    return {key = key, kills = kills, deaths = deaths, assists = assists,
        last = L.Finite(raw.last) and raw.last or nil,
        outcome = (raw.outcome == "K" or raw.outcome == "D") and raw.outcome or nil,
        rival = raw.rival == true, nemesis = raw.nemesis == true}
end

local function lookup(rivalry, e)
    local ok, raw = pcall(rivalry.Standing, e.guid, e.name)
    return ok and clean(raw) or false
end

-- An enemy is asked again only when the history changed (revision), or when his GUID became known;
-- every other call costs one comparison.
local function update(e, rivalry, revision)
    local guid = e.guid or false
    if e.rivalry == nil or e.rivalryRev ~= revision or e.rivalryGuid ~= guid then
        e.rivalry, e.rivalryRev, e.rivalryGuid = lookup(rivalry, e), revision, guid
    end
    e.mark = R.Mark(e)
end

local function forget(e)
    if e.rivalry ~= nil then e.rivalry, e.rivalryRev, e.rivalryGuid, e.mark = nil, nil, nil, nil end
    e.rivalFresh, e.rivalPending = nil, nil
end

-- Called by every scan for the listed enemies.
function R.Refresh(enemies)
    local rivalry = api()
    if not rivalry then
        for _, e in pairs(enemies) do forget(e) end
        return
    end
    local revision = rivalry.revision
    for _, e in pairs(enemies) do update(e, rivalry, revision) end
end

-- The same for one record, for events that need the mark before the scan has finished.
function R.RefreshOne(e)
    local rivalry = api()
    if rivalry then update(e, rivalry, rivalry.revision) else forget(e) end
end

local function enabled()
    local db = NS.App and NS.App.db
    return db and db.rivalList == true
end

-- "nemesis", "rival", "revenge" or nil.
function R.Mark(e)
    local s = e.rivalry
    if not s or not enabled() then return nil end
    if s.nemesis then return "nemesis" end
    if s.rival then return "rival" end
    if s.outcome == "D" then return "revenge" end
    return nil
end

-- "kills : deaths" for the list, nil without a fight or with the setting off.
function R.Balance(e)
    local s = e.rivalry
    if not s or not enabled() or s.kills + s.deaths <= 0 then return nil end
    return s.kills .. " : " .. s.deaths
end

local TAGS = {
    nemesis = {tr("ERZFEIND", "NEMESIS"), tr("Erzfeind", "Nemesis")},
    rival = {tr("RIVALE", "RIVAL"), tr("Rivale", "Rival")},
    revenge = {tr("REVANCHE", "REVENGE"), tr("Revanche", "Revenge")},
}
-- Palette keys of the tag: background, border, text; the edge colour is also the bar colour.
R.Colors = {
    nemesis = {bg = "dangerTop", edge = "dangerEdge", text = "dangerText"},
    rival = {bg = "chipOnBg", edge = "chipOnEdge", text = "chipOnText"},
    revenge = {bg = "accentBlueBg", edge = "accentBlueEdge", text = "accentBlue"},
}
function R.Tag(mark) return TAGS[mark] and TAGS[mark][1] end
function R.Name(mark) return TAGS[mark] and TAGS[mark][2] end

-- "vor 12 Minuten" / "12 minutes ago": the largest whole unit.
function R.Ago(seconds)
    if not L.Finite(seconds) or seconds < 60 then
        return tr("vor weniger als 1 Minute", "less than a minute ago")
    end
    if seconds < 3600 then
        local n = math.floor(seconds / 60)
        return n == 1 and tr("vor 1 Minute", "1 minute ago") or tr("vor " .. n .. " Minuten", n .. " minutes ago")
    elseif seconds < 86400 then
        local n = math.floor(seconds / 3600)
        return n == 1 and tr("vor 1 Stunde", "1 hour ago") or tr("vor " .. n .. " Stunden", n .. " hours ago")
    end
    local n = math.floor(seconds / 86400)
    return n == 1 and tr("vor 1 Tag", "1 day ago") or tr("vor " .. n .. " Tagen", n .. " days ago")
end

-- Tooltip lines for the rival block: {text=, kind="rival"|"hint"}; empty without a standing or with the setting off.
function R.TooltipLines(e, now)
    local s = e.rivalry
    if not s or not enabled() then return {} end
    local mark = R.Mark(e)
    local lines = {{kind = "rival", text = (mark and R.Name(mark) .. " · " or "")
        .. "Kills " .. s.kills .. " · " .. tr("Tode ", "Deaths ") .. s.deaths
        .. " · " .. "Assists " .. s.assists}}
    if s.last then
        local text = tr("Letzter Kampf ", "Last fight ") .. R.Ago(now - s.last)
        if s.outcome == "D" then text = text .. tr(" · Tod", " · death")
        elseif s.outcome == "K" then text = text .. tr(" · Kill", " · kill") end
        lines[#lines + 1] = {kind = "rival", text = text}
    end
    lines[#lines + 1] = {kind = "hint", text = tr("Umschalt-Rechtsklick: Rivalen-Profil", "Shift-right-click: rival profile")}
    return lines
end

local LABELS = {
    nemesis = tr("Erzfeind entdeckt", "Nemesis spotted"),
    rival = tr("Rivale entdeckt", "Rival spotted"),
    revenge = tr("Revanche möglich", "Revenge possible"),
}

-- Meta line of a rival banner: label, class, balance and the last fight.
function R.BannerMeta(event, now)
    local s = event.standing or {}
    local class = event.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[event.class] or event.class)
    local text = (LABELS[event.mark] or "") .. (class and " · " .. class or "")
        .. " · Kills " .. (s.kills or 0) .. " · " .. tr("Tode ", "Deaths ") .. (s.deaths or 0)
    if s.last then text = text .. tr(" · letzter Kampf ", " · last fight ") .. R.Ago(now - s.last) end
    return text
end

R.Icons = {nemesis = "Interface\\Icons\\Ability_Creature_Cursed_02", rival = "Interface\\Icons\\Ability_DualWield",
    revenge = "Interface\\Icons\\Ability_Warrior_Revenge"}
-- Banner name colour: palette keys.
R.BannerColors = {nemesis = "dangerText", rival = "gold", revenge = "accentBlue"}

-- Alerts for a known opponent a scan newly sighted. The kind is decided at the first sighting; the alert waits
-- for the end of combat and is dropped when the player is gone by then.
R.COOLDOWN = 300
R.alerted = {}

-- The first switched-on kind that applies: "nemesis", "rival", "revenge" or nil.
function R.AlertKind(e, db)
    local s = e.rivalry
    if not s then return nil end
    if s.nemesis and db.rivalNemesis then return "nemesis" end
    if s.rival and db.rivalRival then return "rival" end
    if s.outcome == "D" and db.rivalRevenge then return "revenge" end
    return nil
end

function R.Alerts(app, now, combat)
    local available = api() ~= nil
    for _, e in pairs(app.enemies) do
        if e.rivalFresh then
            e.rivalFresh = nil
            e.rivalPending = available and R.AlertKind(e, app.db) or nil
        end
        local kind = e.rivalPending
        if kind then
            if not available or not L.Present(e, now) then
                e.rivalPending = nil
            elseif e.visible and not combat then
                e.rivalPending = nil
                local last = R.alerted[e.key]
                if not last or now - last >= R.COOLDOWN then
                    for key, at in pairs(R.alerted) do
                        if now - at >= R.COOLDOWN then R.alerted[key] = nil end
                    end
                    R.alerted[e.key] = now
                    app:Alert({kind = "rival", mark = kind, name = e.name, class = e.class, standing = e.rivalry})
                    app:ReportEnemy("watch.rival_detected", e, {mark = kind})
                end
            end
        end
    end
end

-- Opens the opponent's profile in the other addon. False when that is not possible, so the caller can
-- do what a right-click did before.
function R.Open(e)
    local s = e and e.rivalry
    local _, community = api()
    if not s or not enabled() or not community then return false end
    local ui = community.UI
    if type(ui) ~= "table" or type(ui.OpenRivalry) ~= "function" then return false end
    return (pcall(ui.OpenRivalry, "rivals", s.key))
end

-- Right-click on a list row: with Shift and a history the rival profile, otherwise the details as before.
function R.RightClick(e)
    if IsShiftKeyDown and IsShiftKeyDown() and R.Open(e) then return end
    NS.SettingsUI.Details(e.name)
end
