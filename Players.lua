local _, NS = ...
local A, L, tr = NS.Adapter, NS.Logic, NS.Text

-- What the player decided about other players and guilds: ignored enemies, private notes and watched guilds.
-- Account-wide per realm, kept beside the history in ZenialWatchHistoryDB.lists; a settings reset leaves it alone.
-- Nothing of it is sent.
local P = {GUILD_COOLDOWN = 300, GUILD_WAIT = 5, NOTE_LETTERS = 80, alerted = {}}
NS.Players = P

-- Only ASCII letters change, whatever the language of the client; that is all a lookup needs.
local function key(name) return type(name) == "string" and name:lower() or nil end

local function lists()
    local db = ZenialWatchHistoryDB
    if type(db) ~= "table" then return nil end
    if type(db.lists) ~= "table" then db.lists = {} end
    local all, realm = db.lists, A.Realm()
    if type(all[realm]) ~= "table" then all[realm] = {} end
    local own = all[realm]
    if type(own.players) ~= "table" then own.players = {} end
    if type(own.guilds) ~= "table" then own.guilds = {} end
    -- Entries made while the client did not know the realm yet move over once it does.
    local early = realm ~= "" and all[""]
    if early then
        for _, part in ipairs({"players", "guilds"}) do
            for k, v in pairs(type(early[part]) == "table" and early[part] or {}) do
                if own[part][k] == nil then own[part][k] = v end
            end
        end
        all[""] = nil
    end
    return own
end

function P.Get(name)
    local own, k = lists(), key(name)
    local entry = own and k and own.players[k]
    return type(entry) == "table" and entry or nil
end

function P.Ignored(name) local e = P.Get(name); return e ~= nil and e.ignored == true end
function P.Note(name) local e = P.Get(name); return e and L.Clean(e.note, P.NOTE_LETTERS) or nil end
function P.GuildWatched(guild)
    local own, k = lists(), key(guild)
    return own ~= nil and k ~= nil and own.guilds[k] ~= nil
end

-- Brings one listed enemy up to date with the lists.
function P.Apply(e)
    local entry = P.Get(e.name)
    e.ignored = entry ~= nil and entry.ignored == true or nil
    e.note = entry and L.Clean(entry.note, P.NOTE_LETTERS) or nil
    e.guildWatched = e.guild ~= nil and P.GuildWatched(e.guild) or nil
    if entry and e.class and entry.class ~= e.class then entry.class = e.class end
end

local function changed()
    for _, e in pairs(NS.App.enemies) do P.Apply(e) end
    NS.Display.RefreshList(); NS.SettingsUI.Refresh()
end

local function edit(name, class, change)
    local own, clean = lists(), L.Clean(name, 60)
    if not own or not clean then return false end
    local k = key(clean)
    local entry = type(own.players[k]) == "table" and own.players[k] or {name = clean}
    entry.class = L.Clean(class, 20) or entry.class
    change(entry)
    own.players[k] = (entry.ignored or entry.note) and entry or nil
    changed()
    return true
end

function P.SetIgnored(name, on, class)
    return edit(name, class, function(entry) entry.ignored = on and true or nil end)
end
function P.SetNote(name, text, class)
    return edit(name, class, function(entry) entry.note = L.Clean(text, P.NOTE_LETTERS) end)
end
function P.SetGuild(guild, on)
    local own, clean = lists(), L.Clean(guild, 64)
    if not own or not clean then return false end
    own.guilds[key(clean)] = on and clean or nil
    changed()
    return true
end

-- Rows for the settings page. kind: "ignored", "note" or "guild".
function P.List(kind)
    local own, out = lists(), {}
    if not own then return out end
    if kind == "guild" then
        for _, name in pairs(own.guilds) do
            name = L.Clean(name, 64)
            if name then out[#out + 1] = {name = name, kind = kind} end
        end
    else
        for _, entry in pairs(own.players) do
            local name = type(entry) == "table" and L.Clean(entry.name, 60)
            local note = name and L.Clean(entry.note, P.NOTE_LETTERS) or nil
            if name and (kind == "ignored" and entry.ignored == true or kind == "note" and note) then
                out[#out + 1] = {name = name, class = L.Clean(entry.class, 20), note = note, kind = kind}
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end
function P.Remove(row)
    if row.kind == "guild" then return P.SetGuild(row.name, false) end
    if row.kind == "note" then return P.SetNote(row.name, nil) end
    return P.SetIgnored(row.name, false)
end

function P.GuildMeta(event)
    local class = event.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[event.class] or event.class)
    return tr("Beobachtete Gilde: ", "Watched guild: ") .. (event.guild or "") .. (class and " · " .. class or "")
end

-- Alerts for an enemy a scan newly sighted: a sound for everyone, a banner for a member of a watched guild.
-- The client may name the guild a moment after the player. Like the rival alerts, this one waits for the end of combat.
function P.Alerts(app, now, combat)
    local db = app.db
    for _, e in pairs(app.enemies) do
        if e.arrived then
            e.arrived = nil
            e.guildUntil = now + P.GUILD_WAIT
            if not e.ignored and not app:Muted() then NS.Sounds.Play(db, "arrival", now, false) end
        end
        if e.guildUntil then
            local waiting = e.guild == nil and now <= e.guildUntil
            if e.ignored or not db.guildAlert or not L.Present(e, now) or not waiting and not e.guildWatched then
                e.guildUntil = nil
            elseif e.guildWatched and e.visible and not combat and not app:Muted() then
                e.guildUntil = nil
                local k = key(e.guild)
                -- One alert per guild for a while, and none on top of a rival alert for the same player.
                if NS.Rivalry.alerted[e.key] ~= now and not (P.alerted[k] and now - P.alerted[k] < P.GUILD_COOLDOWN) then
                    P.alerted[k] = now
                    app:Alert({kind = "guild", name = e.name, class = e.class, guild = e.guild})
                end
            end
        end
    end
end
