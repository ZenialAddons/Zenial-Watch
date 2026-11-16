local _, NS = ...
local A, L, tr = NS.Adapter, NS.Logic, NS.Text

-- Group sharing. Own sightings go to the other Watch users in the group as addon messages, which
-- nobody sees. The optional chat line is an ordinary group message and reaches everybody.
local S = {sent = 0, refused = 0, received = 0, rejected = 0, lines = 0, chatAt = {}, mine = {}}
NS.Share = S

local PREFIX = "ZWatch1"
local SEND_GAP = 1          -- seconds between two sightings: the client refills one addon message a second
local REPEAT_SECONDS = 8    -- an enemy in sight is shared again after this long
local LINE_GAP = 1.5        -- seconds between two chat lines
local LINE_STALE = 4        -- a chat line that could not be written for this long is dropped
local CHAT_SECONDS = 120    -- one chat line per enemy in this time
local MAX_SHARED = 40       -- enemies known only from group members
local MAX_PER_SENDER = 15   -- of those, from one group member
local CHANNELS = {PARTY = true, RAID = true, INSTANCE_CHAT = true}
local CLASSES = {WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true,
    MAGE = true, WARLOCK = true, DRUID = true, DEATHKNIGHT = true, MONK = true, DEMONHUNTER = true, EVOKER = true}

-- The sender name of an addon message has no dependable form, so own messages are told by this number.
S.id = tostring(math.random(100000, 999999999))

-- Watch users who see the same enemy at the same moment would all write the sighting. Each waits a
-- different moment, and the first line reaches the others before theirs is due.
function S.Delay() return .5 + math.random() * 1.5 end

function S.Initialize()
    if type(C_ChatInfo) == "table" then A.Call(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
end

function S.Channel()
    if LE_PARTY_CATEGORY_INSTANCE and A.Call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) == true then return "INSTANCE_CHAT" end
    if A.Call(IsInRaid) == true then return "RAID" end
    if A.Call(IsInGroup) == true then return "PARTY" end
    return nil
end

local function locked()
    return type(C_ChatInfo) == "table" and A.Call(C_ChatInfo.InChatMessagingLockdown) == true
end

-- Map number and zone name; a sighting counts when either matches. The name differs between
-- client languages, the number between the levels of one zone.
function S.Area()
    local map = type(C_Map) == "table" and A.Call(C_Map.GetBestMapForUnit, "player") or nil
    return L.Finite(map) and tostring(map) or "", L.Clean(A.Call(GetZoneText), 60) or ""
end

-- Names from other players end up in a targeting macro, so nothing a macro could read as syntax
-- passes. Player names here always have a first name and a surname; unit tokens do not.
function S.SafeName(name)
    return type(name) == "string" and #name >= 3 and #name <= 60 and L.Clean(name, 60) == name
        and name:find(" ", 1, true) ~= nil and not name:find("[%[%]/;\\]")
end

function S.Line(e, kind)
    local class = e.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.class] or e.class)
    local detail = e.level and "Lvl " .. e.level .. (class and " " .. class or "") or class
    return "[PVP] " .. e.name .. (detail and " (" .. detail .. ")" or "") .. " "
        .. (kind == "target" and tr("visiert mich an", "is targeting me") or tr("gesichtet", "spotted"))
end

-- Called for every enemy the scan reads. `fresh`: not seen by this client for a while;
-- `started`: an observed change to targeting me.
function S.Notify(e, fresh, started, targeting, now)
    local mode = NS.App.db.groupNotify
    if mode == "seen" and fresh then
        e.line = targeting and "target" or "seen"
        e.lineDue = now + (targeting and 0 or S.Delay())
    elseif mode == "target" and started then
        e.line, e.lineDue = "target", now
    end
end

-- One sighting to the Watch users. False when the client refused it, so it is tried again.
local function post(e, now, channel)
    local map, zone = S.Area()
    local mine = S.mine[e.key]
    local age = mine and now - mine < CHAT_SECONDS and math.floor(now - mine) or ""
    local text = table.concat({"S", S.id, e.name, e.class or "", e.level or 0, map, zone, age}, "\t")
    S.sentAt = now
    if #text > 250 then e.shareOut = now; return false end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, channel)
    local codes = type(Enum) == "table" and Enum.SendAddonMessageResult
    local success = type(codes) == "table" and codes.Success or 0
    -- Older implementations return nothing; an unreadable result cannot be judged.
    if ok and (not A.Public(result) or result == nil or result == true or result == success) then
        e.shareOut = now
        S.sent = S.sent + 1
        return true
    end
    S.refused = S.refused + 1
    return false
end

local function sending()
    local channel = S.Channel()
    if not channel or locked() or type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then return nil end
    return channel
end

-- At most one chat line per call. Lines that cannot be written are dropped, not kept: an old
-- sighting is no news.
local function chat(app, now)
    local mode = app.db.groupNotify
    local channel = mode ~= "off" and not app.limited and S.Channel() or nil
    local send = type(C_ChatInfo) == "table" and C_ChatInfo.SendChatMessage or SendChatMessage
    local open = channel and type(send) == "function" and not locked()
    local paused = S.lineAt and now - S.lineAt < LINE_GAP
    for _, e in pairs(app.enemies) do
        local kind = e.line
        if kind and (not open or not e.visible or now - e.lineDue > LINE_STALE) then
            e.line, e.lineDue = nil, nil
        elseif kind and not paused and now >= e.lineDue then
            e.line, e.lineDue = nil, nil
            if kind == "target" and e.target ~= true then kind = "seen" end
            if kind == "seen" and mode ~= "seen" then kind = nil end
            -- A sighting is written once in the group. "Targeting me" is about this player, so only
            -- an own line holds it back.
            local last
            if kind == "target" then last = S.mine[e.key] else last = S.chatAt[e.key] end
            if kind and not (last and now - last < CHAT_SECONDS) and pcall(send, S.Line(e, kind), channel) then
                S.chatAt[e.key], S.mine[e.key], S.lineAt = now, now, now
                S.lines = S.lines + 1
                paused = true
                -- The Watch users hear of it at once, ahead of the pacing, so they do not write it too.
                if sending() then post(e, now, channel) end
            end
        end
    end
end

local function share(app, now)
    if S.sentAt and now - S.sentAt < SEND_GAP then return end
    local pick
    for _, e in pairs(app.enemies) do
        if e.visible and e.name and (not e.shareOut or now - e.shareOut >= REPEAT_SECONDS)
            and (not pick or (e.shareOut or 0) < (pick.shareOut or 0)) then pick = e end
    end
    if not pick then return end
    local channel = sending()
    if channel then post(pick, now, channel) end
end

function S.Tick(now)
    local app = NS.App
    chat(app, now)
    share(app, now)
    if not S.prunedAt or now - S.prunedAt > 30 then
        S.prunedAt = now
        for key, at in pairs(S.chatAt) do
            if now - at >= CHAT_SECONDS then S.chatAt[key] = nil end
        end
        for key, at in pairs(S.mine) do
            if now - at >= CHAT_SECONDS then S.mine[key] = nil end
        end
    end
end

local function text(value)
    return A.Public(value) and type(value) == "string" and value or nil
end

function S.Receive(prefix, message, channel, sender)
    prefix, message, channel = text(prefix), text(message), text(channel)
    if prefix ~= PREFIX or not message or #message > 255 or not CHANNELS[channel or ""] then return end
    local app = NS.App
    if not app.active then return end
    local id, name, class, level, map, zone, age =
        message:match("^S\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
    if not id or id == S.id then return end
    local ownMap, ownZone = S.Area()
    if not (map ~= "" and map == ownMap or zone ~= "" and zone == ownZone) then return end
    local realm = A.Realm()
    if not realm then return end
    if not S.SafeName(name) or name == A.FullName("player") then S.rejected = S.rejected + 1; return end
    local now, key = A.Clock(), realm .. "/" .. name
    age = tonumber(age)
    -- Somebody wrote the chat line for this enemy. A running wait is never extended, so repeating
    -- the claim does not silence this client for longer than one honest line would.
    local known = S.chatAt[key]
    if age and age >= 0 and age < CHAT_SECONDS and not (known and now - known < CHAT_SECONDS) then
        S.chatAt[key] = now - age
    end
    S.received = S.received + 1
    local e = app.enemies[key]
    -- What this client reads itself always wins over a group member's view.
    if e and e.visible then return end
    sender = L.Clean(text(sender), 40) or "?"
    if not e then
        local total, same = 0, 0
        for _, other in pairs(app.enemies) do
            if other.sharedAt and not other.visible then
                total = total + 1
                if other.sharedBy == sender then same = same + 1 end
            end
        end
        if total >= MAX_SHARED or same >= MAX_PER_SENDER then return end
        -- The targeting state of this login stays, so a later own sighting does not warn twice.
        e = L.Copy(app.targetStates[key]) or {}
        e.key, e.name, e.realm, e.visible = key, name, realm, false
        app.enemies[key] = e
    end
    -- Class and level from the group only describe an enemy this client has not read itself;
    -- the scan drops them with the first own sighting.
    if not e.ownSeen then
        level = tonumber(level)
        e.class = CLASSES[class] and class or nil
        e.level = level and level >= 1 and level <= 255 and math.floor(level) or nil
        e.borrowed = true
    end
    e.lastSeen, e.sharedAt, e.sharedBy = now, now, sender
end
