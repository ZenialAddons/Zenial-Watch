local addonName, NS = ...
-- Settings of Watch: the pages are described here and built from the shared Window (frame) and Form (rows). The same
-- description fills the standalone window (/zwatch) and the view embedded in the Community addon manager.
local U = {views = {}}
NS.SettingsUI = U
local T, K, tr, L, A = NS.Theme, NS.Kit, NS.Text, NS.Logic, NS.Adapter
local Window, Form = NS.Window, NS.Form

-- Texts are handed to the shared parts as {de, en} and resolved here, in the language of the client.
local function t(de, en) return {de, en} end
local function trans(value)
    if type(value) == "table" then return tr(value[1], value[2]) end
    return value
end

local function channels() return {{"Master", "Master"}, {"SFX", "SFX"}, {"Dialog", "Dialog"}} end

U.Fonts = {{"standard", tr("Standard", "Standard")}, {"comic", tr("Comic", "Comic")}, {"epic", tr("Episch", "Epic")},
    {"heavy", tr("Kräftig", "Heavy")}}
U.ListModes = {{"auto", tr("Automatisch bei Gegnern", "Automatically with enemies")}, {"always", tr("Immer sichtbar", "Always visible")},
    {"manual", tr("Manuell öffnen", "Open manually")}}
U.NotifyModes = {{"off", tr("Aus", "Off")}, {"seen", tr("Jeden erkannten Gegner", "Every detected enemy")},
    {"target", tr("Nur Gegner, die mich anvisieren", "Only enemies targeting me")}}

-- Hint for an empty history list: filtered, recording off, or simply nothing recorded yet.
function U.HistoryEmptyText(empty, query, filter)
    if not empty then return "" end
    if (query or "") ~= "" or (filter or "all") ~= "all" then
        return tr("Keine Treffer.\nSuche leeren oder Filter auf „Alle Ereignisse“ stellen.",
            "No matches.\nClear the search or set the filter to “All events”.")
    elseif not NS.App.db.historyEnabled then
        return tr("Die Aufzeichnung ist aus.\nAktiviere oben „Ereignisse aufzeichnen“.", "Recording is off.\nEnable “Record events” above.")
    end
    return tr("Noch keine Ereignisse aufgezeichnet.\nSie erscheinen hier, sobald dich ein Gegner anvisiert oder verschwindet.",
        "No events recorded yet.\nThey appear here when an enemy targets you or stealths.")
end

-- The version comes from the TOC, so the diagnostics cannot disagree with the installed addon.
local function version()
    local get = type(C_AddOns) == "table" and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local ok, value = pcall(get, addonName, "Version")
    return ok and type(value) == "string" and value ~= "" and value or "?"
end

U.Version = version

-- How the stealth detection does: what the game lets through, and which of the three ways found something.
local function stealthLines(diag)
    if not diag then return "" end
    local names = {never = tr("lesbar", "readable"), always = tr("geheim", "secret"),
        contextual = tr("bei Gegnern geheim", "secret for enemies"), unknown = tr("unbekannt", "unknown")}
    local s = diag.secrecy
    return table.concat({
        tr("Zauber anderer Spieler: ", "Casts of other players: ") .. tr("Verstohlenheit ", "Stealth ") .. names[s[1784]]
            .. tr(" · Verschwinden ", " · Vanish ") .. names[s[1856]] .. tr(" · Schleichen ", " · Prowl ") .. names[s[5215]]
            .. tr(" · Schattenmimik ", " · Shadowmeld ") .. names[s[20580]],
        tr("Zauber von Gegnern: ", "Enemy casts: ") .. diag.castsReadable .. tr(" lesbar · ", " readable · ") .. diag.castsHidden
            .. tr(" geheim · ", " secret · ") .. diag.castsHiddenUnit .. tr(" ohne lesbaren Zaubernden", " without a readable caster"),
        tr("Buffs von Tarnklassen: ", "Buffs of stealth classes: ") .. diag.aurasReadable .. tr(" lesbar · ", " readable · ")
            .. diag.aurasHidden .. tr(" geheim", " secret"),
        tr("Stealth erkannt: ", "Stealth detected: ") .. diag.spell .. tr(" am Zauber · ", " by cast · ") .. diag.seen
            .. tr(" am Buff · ", " by buff · ") .. diag.hidden .. tr(" vermutet, davon ", " concluded, of these ") .. diag.back
            .. tr(" gleich wieder sichtbar · ", " back at once · ") .. diag.dropped .. tr(" verworfen", " dropped"),
    }, "\n")
end

function U.DiagnosticText()
    local app = NS.App
    return table.concat({
        "ZENIAL Watch " .. version(), app.status,
        tr("Namensplaketten: ", "Nameplates: ") .. (A.Nameplates() and tr("An", "On") or tr("Aus", "Off")),
        tr("Target-Ereignisse: ", "Target events: ") .. app.counts.target,
        tr("Stealth-Ereignisse: ", "Stealth events: ") .. app.counts.stealth,
        stealthLines(app.diag),
        tr("Geschützte Antworten ausgelassen: ", "Protected responses skipped: ") .. A.restricted,
        tr("Gruppe: ", "Group: ") .. NS.Share.sent .. tr(" gesendet · ", " sent · ") .. NS.Share.refused
            .. tr(" vom Client abgewiesen · ", " refused by the client · ") .. NS.Share.received
            .. tr(" empfangen · ", " received · ") .. NS.Share.rejected .. tr(" abgelehnt · ", " rejected · ")
            .. NS.Share.lines .. tr(" Chatzeilen", " chat lines"),
        tr("Nicht verfügbare Events: ", "Unavailable events: ")
            .. (#app.missingEvents == 0 and tr("Keine", "None") or table.concat(app.missingEvents, ", ")),
        NS.Sounds.error or "",
        tr("Erkennung kann bei geschützten Spieldaten eingeschränkt sein.", "Detection may be limited by protected game data."),
    }, "\n")
end

---------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------

-- Every setting is read from and written to the live settings table; a changed setting goes through App:Changed.
-- Rows that only hold a state of the page (search, filter, new sound) are `silent` and refresh their page instead.
local function context()
    return {
        tr = trans,
        default = function(key) return L.Defaults[key] end,
        read = function(key) return NS.App.db[key] end,
        write = function(key, value) NS.App.db[key] = value end,
        changed = function() NS.App:Changed() end,
    }
end

-- The form fills the page; the page rolls with it.
local function newForm(page, view)
    local form = Form.New(context(), page.content, view.formWidth)
    page.form = form
    page.refresh = function()
        form:Refresh()
        page.content:SetHeight(math.max(1, form:Height()))
    end
    return form
end

local function merge(spec, extra)
    for key, value in pairs(extra or {}) do spec[key] = value end
    return spec
end

local function toggle(form, key, de, en, extra)
    return form:Toggle(merge({key = key, label = t(de, en)}, extra))
end

-- Limits come from L.Bounds; the step is .1 for scales and the sound pause, else 1. Saved while dragging.
local function slider(form, key, de, en, extra)
    local bounds = L.Bounds[key]
    local step = (key:find("Scale") or key == "soundPause") and .1 or 1
    return form:Slider(merge({key = key, label = t(de, en), min = bounds[1], max = bounds[2], step = step, live = true}, extra))
end

local function select(form, key, de, en, options, extra)
    return form:Select(merge({key = key, label = t(de, en), options = options}, extra))
end

local function notInCombat() return not A.Combat() end

local function listen(view, kind, own)
    return {text = t("Anhören", "Listen"), onClick = function()
        NS.Sounds.Play(own and NS.App.db or NS.Setup.PreviewConfig(NS.App.db), kind, A.Clock(), true)
        if NS.Sounds.error then view:SetStatus(NS.Sounds.error, "warning") end
    end}
end

local function statusText()
    local range = A.NameplateRange()
    return NS.App.status .. "\n"
        .. (A.Nameplates() and tr("Namensplaketten aktiv.", "Nameplates enabled.") or tr("Namensplaketten aus: Gegner können fehlen.", "Nameplates off: enemies may be missed."))
        .. (range and tr(" Reichweite: ", " Range: ") .. range or "")
end

---------------------------------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------------------------------

local builders = {}

function builders.general(page, view)
    local form = newForm(page, view)
    form:Card()
    toggle(form, "enabled", "Watch aktivieren", "Enable Watch")
    toggle(form, "world", "Offene Welt", "Open world")
    toggle(form, "battleground", "Schlachtfelder (Erkennung eingeschränkt)", "Battlegrounds (limited detection)")
    toggle(form, "arena", "Arenen (Erkennung eingeschränkt)", "Arenas (limited detection)")
    form:Card()
    form:Note({text = statusText})
    -- The two nameplate actions appear only while they can improve detection.
    form:Buttons({
        {text = t("Namensplaketten einschalten", "Enable enemy nameplates"), visible = function() return not A.Nameplates() end,
            enabled = notInCombat, onClick = function() A.EnableNameplates(); NS.App:Changed() end},
        {text = t("Gegner früher erkennen: Reichweite erhöhen", "Detect enemies earlier: raise range"),
            visible = function() local range = A.NameplateRange(); return range ~= nil and range < A.MaxNameplateRange end,
            enabled = notInCombat, onClick = function() A.RaiseNameplateRange(); NS.App:Changed() end},
        {text = t("Ersteinrichtung öffnen", "Open setup wizard"), onClick = function() NS.Setup.Open() end},
        {text = t("Einstellungen zurücksetzen", "Reset settings"), onClick = function()
            view:Confirm({
                title = t("Einstellungen zurücksetzen", "Reset settings"),
                text = t("Alle Einstellungen werden auf die Standardwerte zurückgesetzt.", "All settings are set back to their defaults."),
                accept = t("Zurücksetzen", "Reset"), variant = "danger",
                onAccept = function()
                    -- Wizard progress and the window placement are not settings; they survive the reset.
                    local setup, window = NS.App.db.setup, NS.App.db.window
                    NS.App.db = L.Copy(L.Defaults); NS.App.db.setup, NS.App.db.window = setup, window
                    NS.App:Changed()
                end,
            })
        end},
    })
    local shown
    page.data = function()
        local text = statusText()
        if text ~= shown then shown = text; page.refresh() end
    end
end

function builders.alerts(page, view)
    local form = newForm(page, view)
    form:Card()
    toggle(form, "targetEnabled", "Target-Warnung aktivieren", "Enable targeting alerts")
    toggle(form, "targetCombat", "Target auch im Kampf melden", "Target alerts in combat")
    toggle(form, "stealthEnabled", "Stealth-Warnung aktivieren", "Enable stealth alerts")
    toggle(form, "stealthCombat", "Stealth auch im Kampf melden", "Stealth alerts in combat")
    toggle(form, "rogue", "Schurke: Verstohlenheit und Verschwinden", "Rogue: Stealth and Vanish")
    toggle(form, "druid", "Druide: Schleichen", "Druid: Prowl")
    toggle(form, "nightelf", "Nachtelf: Schattenmimik", "Night elf: Shadowmeld")
    toggle(form, "stealthGuess", "Auch warnen, wenn ein naher Gegner plötzlich verschwindet", "Also warn when a close enemy suddenly disappears",
        {desc = t("Vermutung, kann falsch sein.", "A guess, can be wrong.")})
    toggle(form, "flightMute", "Auf Flugrouten nicht warnen", "No alerts on flight paths")
    form:Card()
    slider(form, "repeatSeconds", "Target-Wiederholungsabstand (s)", "Target repeat gap (s)")
    toggle(form, "targetGraphics", "Target-Banner anzeigen", "Show target banners")
    toggle(form, "stealthGraphics", "Stealth-Banner anzeigen", "Show stealth banners")
    toggle(form, "targetChat", "Target im eigenen Chat", "Target in local chat")
    toggle(form, "stealthChat", "Stealth im eigenen Chat", "Stealth in local chat")
    select(form, "groupNotify", "Im Gruppenchat melden", "Announce in group chat", U.NotifyModes)
end

-- Placing banners and list works on the live settings; the shared preview and placement code asks for this object.
local placer = setmetatable({}, {__index = function(_, key) if key == "draft" then return NS.App.db end end})
function placer:Changed() NS.App:Changed() end

function builders.display(page, view)
    local form = newForm(page, view)
    form:Card()
    form:Buttons({
        {text = t("Target testen", "Test target"), onClick = function() NS.Display.Preview(NS.App.db, "target") end},
        {text = t("Stealth testen", "Test stealth"), onClick = function() NS.Display.Preview(NS.App.db, "stealth") end},
        {text = t("Banner und Liste positionieren", "Position banners and list"), onClick = function() NS.Display.Placement(placer) end},
    })
    form:Card()
    toggle(form, "locked", "Banner sperren (entsperrt: Anker zum Verschieben)", "Lock banners (unlocked: anchors to drag)")
    toggle(form, "separate", "Getrennte Bannerpositionen", "Separate banner positions")
    slider(form, "duration", "Anzeigedauer (s)", "Display duration (s)")
    slider(form, "bannerScale", "Bannerskalierung", "Banner scale")
    slider(form, "fontSize", "Schriftgröße", "Font size")
    select(form, "font", "Schriftstil", "Font style", U.Fonts)
    form:Color({key = "targetColor", label = t("Target-Farbe", "Target color")})
    form:Color({key = "stealthColor", label = t("Stealth-Farbe", "Stealth color")})
    form:Card()
    slider(form, "x", "Gemeinsam: horizontal", "Shared: horizontal")
    slider(form, "y", "Gemeinsam: vertikal", "Shared: vertical")
    slider(form, "targetX", "Target: horizontal", "Target: horizontal")
    slider(form, "targetY", "Target: vertikal", "Target: vertical")
    slider(form, "stealthX", "Stealth: horizontal", "Stealth: horizontal")
    slider(form, "stealthY", "Stealth: vertikal", "Stealth: vertical")
end

function builders.nearby(page, view)
    local form = newForm(page, view)
    form:Card()
    select(form, "listMode", "Sichtbarkeit", "Visibility", U.ListModes)
    toggle(form, "listGuild", "Gilde anzeigen", "Show guild")
    toggle(form, "listLocked", "Liste sperren (Position und Größe)", "Lock list (position and size)")
    slider(form, "listRows", "Maximale Zeilen", "Maximum rows")
    slider(form, "listWidth", "Listenbreite", "List width")
    slider(form, "listScale", "Listenskalierung", "List scale")
    slider(form, "listHold", "Nicht erfasste Gegner behalten (s)", "Keep unseen enemies (s)")
    select(form, "listAnchor", "Bezugspunkt", "Anchor", {{"TOPLEFT", t("Oben links", "Top left")}, {"TOPRIGHT", t("Oben rechts", "Top right")}})
    slider(form, "listX", "Liste: horizontal", "List: horizontal")
    slider(form, "listY", "Liste: vertikal", "List: vertical")
    form:Card()
    form:Buttons({{text = t("Liste öffnen / schließen", "Open / close list"), onClick = function()
        NS.Display.manual = not NS.Display.manual; NS.Display.RefreshList()
    end}})
    form:Note({text = t("Die Liste wächst mit der Zahl der Gegner bis zur maximalen Zeilenzahl. Die Kopfleiste ziehen verschiebt sie, die Ecke unten rechts ändert Breite und Zeilenzahl; im Kampf mit gebundenen Zeilen bleibt sie fest. „Liste öffnen“ zeigt sie auch ohne Gegner, zum Beispiel zum Platzieren. Linksklick wählt erreichbare Gegner außerhalb des Kampfes, Rechtsklick öffnet deren Verlauf. Ausgegraute Einträge sind vergangene Beobachtungen.",
        "The list grows with the number of enemies up to the maximum rows. Drag the header to move it, the bottom-right corner to change width and rows; in combat with bound rows it stays fixed. “Open list” shows it without enemies too, for example to place it. Left-click targets accessible enemies outside combat, right-click opens their history. Grey rows are past observations.")})
end

-- Page "Rivals": the history comes from ZENIAL Community; without it every control is locked.
function builders.rivals(page, view)
    local R = NS.Rivalry
    local form = newForm(page, view)
    local missing = t("Rivalen brauchen ZENIAL Community ab 6.5.0.", "Rivals need ZENIAL Community 6.5.0 or later.")
    local function available()
        if R.Available() then return true end
        return false, missing
    end
    local function bountyAvailable()
        if R.BountyAvailable() then return true end
        return false, t("Kopfgeld braucht eine neuere Version von ZENIAL Community.", "Bounties need a newer version of ZENIAL Community.")
    end
    form:Card()
    form:Note({text = t("Nutzt deinen Rivalen-Verlauf aus ZENIAL Community. Davon wird nichts an die Gruppe gesendet.",
        "Uses your rival history from ZENIAL Community. None of it is sent to your group.")})
    form:Note({tone = "warning", text = function() return R.Available() and "" or missing end})
    toggle(form, "rivalList", "Bekannte Gegner in der Liste kennzeichnen", "Mark known enemies in the list", {enabled = available})
    toggle(form, "rivalNemesis", "Warnung bei Erzfeind", "Alert for your nemesis", {enabled = available})
    toggle(form, "rivalBounty", "Warnung bei Kopfgeld", "Alert for a bounty", {enabled = bountyAvailable})
    toggle(form, "rivalRival", "Warnung bei Rivalen", "Alert for rivals", {enabled = available})
    toggle(form, "rivalRevenge", "Warnung bei offener Revanche", "Alert when revenge is open", {enabled = available})
    form:Note({text = t("Je Spieler höchstens eine Warnung in 5 Minuten. Im Kampf wird nicht gewarnt.",
        "At most one alert per player in 5 minutes. No alerts in combat.")})
    toggle(form, "rivalSound", "Rivalen-Sound", "Rival sound", {enabled = available})
    select(form, "rivalSoundID", "Klang", "Sound", function() return NS.Sounds.Catalog(NS.App.db) end,
        {parent = "rivalSound", enabled = available, button = listen(view, "rival", true)})
    form:Buttons({
        {text = t("Erzfeind testen", "Test nemesis"), enabled = available, onClick = function() NS.Display.Preview(NS.App.db, "rival", "nemesis") end},
        {text = t("Kopfgeld testen", "Test bounty"), enabled = bountyAvailable, onClick = function() NS.Display.Preview(NS.App.db, "rival", "bounty") end},
        {text = t("Rivale testen", "Test rival"), enabled = available, onClick = function() NS.Display.Preview(NS.App.db, "rival", "rival") end},
        {text = t("Revanche testen", "Test revenge"), enabled = available, onClick = function() NS.Display.Preview(NS.App.db, "rival", "revenge") end},
    })
    form:Card(t("Kopfgeld", "Bounties"), t("Mindestens 3 Kills an mindestens 2 Community-Mitgliedern in 30 Tagen. Gezählt wird, was gemeldet wurde, während du online warst.",
        "At least 3 kills on at least 2 community members in 30 days. Counted is what was reported while you were online."))
    form:Note({text = function()
        local lines, now = {}, A.Epoch()
        for i, b in ipairs(R.Bounties(10)) do
            local class = b.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[b.class] or b.class)
            local last = R.BountyLast(b, now)
            lines[i] = b.name .. (class and " · " .. class or "") .. (b.level and " · " .. b.level or "") .. " · " .. R.BountyText(b)
                .. (last and " · " .. last or "")
        end
        return #lines > 0 and table.concat(lines, "\n") or tr("Zurzeit steht auf niemanden ein Kopfgeld.", "There is no bounty on anyone right now.")
    end})
    form:Card(t("Vorschau der Liste", "List preview"))
    local samples = {
        {name = tr("Testgegner Eins", "Test enemy one"), level = 60, class = "WARRIOR", mark = "nemesis", balance = "2 : 7",
            status = NS.Labels.target, targeting = true},
        {name = tr("Testgegner Zwei", "Test enemy two"), level = 58, class = "ROGUE", mark = "rival", balance = "4 : 3",
            status = NS.Labels.notTarget},
    }
    page.samples = {}
    form:Custom({height = 2 * 44 + 4,
        build = function(frame)
            for i = 1, #samples do
                local row = NS.Display.CreateSampleRow(frame)
                row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -4 - (i - 1) * 44)
                page.samples[i] = row
            end
        end,
        refresh = function()
            for i, row in ipairs(page.samples) do NS.Display.SetSampleRow(row, samples[i], NS.App.db.rivalList == true) end
        end})
    -- Scans call this while the page is open, so a Community that loads later unlocks the controls.
    local function state()
        return tostring(R.Available()) .. (R.BountyAvailable() and tostring(_G.ZenialCommunity.Bounty.revision) or "-")
    end
    local known = state()
    page.data = function()
        local now = state()
        if known ~= now then known = now; page.refresh() end
    end
end

-- Page "Players and guilds": what the right-click menu of the list collected, and adding by name.
function builders.players(page, view)
    local P = NS.Players
    local form = newForm(page, view)
    local state = {kind = "ignored", name = "", page = 1}
    local ROWS, ROW_HEIGHT = 8, 40
    local rows, list, empty = {}, {}, nil
    form:Card()
    form:Note({text = t("Rechtsklick auf einen Gegner in der Liste: ignorieren, Notiz schreiben oder seine Gilde beobachten. Ignorierte Gegner fehlen in der Liste und lösen keine Warnung aus.",
        "Right-click an enemy in the list to ignore the player, write a note or watch the guild. Ignored enemies are not listed and cause no alerts.")})
    toggle(form, "guildAlert", "Warnung bei beobachteter Gilde", "Alert for a watched guild",
        {desc = t("Je Gilde höchstens eine Warnung in 5 Minuten, nicht im Kampf.", "At most one alert per guild in 5 minutes, not in combat.")})
    form:Buttons({{text = t("Warnung testen", "Test alert"), onClick = function() NS.Display.Preview(NS.App.db, "guild") end}})
    form:Card()
    form:Select({key = "playersKind", label = t("Anzeigen", "Show"), default = "ignored", silent = true, onChange = function() page.refresh() end,
        options = {{"ignored", t("Ignorierte Gegner", "Ignored enemies")}, {"note", t("Gegner mit Notiz", "Enemies with a note")},
            {"guild", t("Beobachtete Gilden", "Watched guilds")}},
        get = function() return state.kind end, set = function(value) state.kind = value; state.page = 1 end})
    form:Input({key = "playersName", label = t("Name", "Name"), maxLetters = 60, silent = true,
        visible = function() return state.kind ~= "note" end,
        get = function() return state.name end, set = function(value) state.name = value or "" end,
        button = {text = t("Hinzufügen", "Add"), onClick = function()
            form:ReleaseInput()
            local name, guild = L.Clean(state.name, 60), state.kind == "guild"
            if not name or not guild and not NS.Share.SafeName(name) then
                view:SetStatus(guild and tr("Gildennamen eintragen.", "Enter a guild name.")
                    or tr("Vollen Namen eintragen: Vorname und Nachname.", "Enter the full name: first name and surname."), "warning")
                return
            end
            state.name = ""; view:SetStatus("")
            if guild then P.SetGuild(name, true) else P.SetIgnored(name, true) end
        end}})
    form:Custom({height = function() return math.max(1, math.min(ROWS, #list - (state.page - 1) * ROWS)) * ROW_HEIGHT end,
        build = function(frame)
            for i = 1, ROWS do
                local row = CreateFrame("Frame", nil, frame)
                row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
                row:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT)
                row:SetHeight(ROW_HEIGHT)
                row.remove = T.Button(row, tr("Entfernen", "Remove"), 120, 26, function() P.Remove(row.entry) end, "secondary")
                row.remove:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -4)
                row.top = K.Text(row, "", "body", "text")
                row.top:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -3); row.top:SetPoint("TOPRIGHT", row, "TOPRIGHT", -128, -3)
                row.top:SetHeight(18); row.top:SetWordWrap(false)
                row.meta = K.Text(row, "", "caption", "muted")
                row.meta:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -21); row.meta:SetPoint("TOPRIGHT", row, "TOPRIGHT", -128, -21)
                row.meta:SetHeight(14); row.meta:SetWordWrap(false)
                rows[i] = row
            end
            empty = K.Text(frame, "", "body", "dim")
            empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -10)
            page.players = rows
        end,
        refresh = function()
            list = P.List(state.kind)
            state.page = math.max(1, math.min(state.page, math.ceil(#list / ROWS)))
            for i, row in ipairs(rows) do
                local entry = list[(state.page - 1) * ROWS + i]
                row.entry = entry; row:SetShown(entry ~= nil)
                if entry then
                    local class = entry.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[entry.class] or entry.class)
                    row.top:SetText(entry.name .. (class and " · " .. class or ""))
                    row.meta:SetText(entry.note or "")
                end
            end
            empty:SetText(#list == 0 and tr("Noch keine Einträge.", "No entries yet.") or "")
        end})
    local function more() return #list > ROWS end
    form:Buttons({
        {text = t("Zurück", "Previous"), visible = more, onClick = function() state.page = state.page - 1; page.refresh() end},
        {text = t("Weiter", "Next"), visible = more, onClick = function() state.page = state.page + 1; page.refresh() end},
    })
end

-- The custom sounds are listed on one page; every view rebuilds it when the list changes.
function U.RebuildSounds()
    for _, view in ipairs(U.views) do view:Rebuild("sounds") end
end

function builders.sounds(page, view)
    local form = newForm(page, view)
    local state = {name = "", file = "warning.wav"}
    local function soundCard(kind, de, en)
        form:Card()
        toggle(form, kind .. "Sound", de, en)
        select(form, kind .. "SoundID", "Klang", "Sound", function() return NS.Sounds.Catalog(NS.App.db) end,
            {parent = kind .. "Sound", button = listen(view, kind, false)})
        select(form, kind .. "Channel", "Soundkanal", "Sound channel", channels())
    end
    soundCard("target", "Target-Sound", "Target sound")
    soundCard("stealth", "Stealth-Sound", "Stealth sound")
    soundCard("guild", "Sound bei beobachteter Gilde", "Sound for a watched guild")
    soundCard("arrival", "Sound bei jedem neuen Gegner", "Sound for every new enemy")
    form:Card()
    slider(form, "soundPause", "Gemeinsame Soundpause (s)", "Shared sound pause (s)")
    form:Note({text = t("Eigene Dateien: Interface\\ZenialSounds\\ · WAV, OGG oder MP3. Nach neuen Dateien WoW neu starten.",
        "Custom files: Interface\\ZenialSounds\\ · WAV, OGG or MP3. Restart WoW after adding files.")})
    form:Input({key = "soundName", label = t("Soundname", "Sound name"), maxLetters = 160, silent = true,
        get = function() return state.name end, set = function(value) state.name = value or "" end})
    form:Input({key = "soundFile", label = t("Datei", "File"), maxLetters = 160, silent = true,
        get = function() return state.file end, set = function(value) state.file = value or "" end,
        button = {text = t("Sound hinzufügen", "Add sound"), onClick = function()
            form:ReleaseInput()
            if NS.Sounds.Add(NS.App.db, state.name, state.file) then
                NS.App:Changed(); U.RebuildSounds()
            else
                view:SetStatus(tr("Name, relativen Dateipfad und Limit von 50 Sounds prüfen.", "Check name, relative file path and 50-sound limit."), "warning")
            end
        end}})
    for _, item in ipairs(NS.App.db.customSounds) do
        local id, label = item.id, item.name .. " · " .. item.file
        form:Custom({height = 38, build = function(frame)
            local remove = T.Button(frame, tr("Entfernen", "Remove"), 120, 26, function()
                NS.Sounds.Remove(NS.App.db, id); NS.App:Changed(); U.RebuildSounds()
            end, "secondary")
            remove:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -6)
            local text = K.Text(frame, label, "body", "text")
            text:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -11)
            text:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -128, -11)
            text:SetHeight(18); text:SetWordWrap(false)
        end})
    end
end

function builders.history(page, view)
    local form = newForm(page, view)
    local state = {query = "", filter = "all", page = 1}
    view.history = state
    local rows, empty = {}, nil
    local ROW_HEIGHT = 40
    -- Searching, filtering and paging change only what this page shows; the recording switch is a setting.
    local function show() page.refresh() end

    form:Card()
    toggle(form, "historyEnabled", "Ereignisse aufzeichnen", "Record events",
        {desc = t("7 Tage · maximal 1.000 Ereignisse je Charakter. Ausgabe und Aufzeichnung sind unabhängig.",
            "7 days · up to 1,000 events per character. Recording is independent of output.")})
    form:Input({key = "historySearch", label = t("Spieler suchen", "Search players"), maxLetters = 160, silent = true,
        onChange = show,
        get = function() return state.query end, set = function(value) state.query = value or ""; state.page = 1 end})
    form:Select({key = "historyFilter", label = t("Ereignisse", "Events"), default = "all", silent = true, onChange = show,
        options = {{"all", t("Alle Ereignisse", "All events")}, {"target", t("Target", "Target")}, {"stealth", t("Stealth", "Stealth")}},
        get = function() return state.filter end, set = function(value) state.filter = value; state.page = 1 end})
    -- The search follows the typing.
    local search = form:Row("historySearch")
    if search and search.control and search.control.HookScript then
        search.control:HookScript("OnTextChanged", function(box, user)
            if user then state.query = box:GetText(); state.page = 1; page.refresh() end
        end)
    end
    form:Card()
    form:Custom({height = 10 * ROW_HEIGHT,
        build = function(frame)
            for i = 1, 10 do
                local top = K.Text(frame, "", "body", "text")
                top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT - 2)
                top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT - 2)
                top:SetHeight(18); top:SetWordWrap(false)
                local meta = K.Text(frame, "", "caption", "muted")
                meta:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT - 20)
                meta:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT - 20)
                meta:SetHeight(14); meta:SetWordWrap(false)
                rows[i] = {top = top, meta = meta}
            end
            empty = K.Text(frame, "", "body", "dim")
            empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -20)
            empty:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -20, -20)
            empty:SetHeight(90); empty:SetJustifyH("CENTER"); empty:SetJustifyV("MIDDLE"); empty:SetWordWrap(true); empty:Hide()
            page.rows, page.empty = rows, empty
        end,
        refresh = function()
            page.seen = NS.App.historyVersion
            local list = NS.History.Filter(NS.App.history, A.Scope(), state.query, state.filter)
            local total = math.max(1, math.ceil(#list / 10))
            state.page = math.min(state.page, total)
            state.total, state.count = total, #list
            for i, row in ipairs(rows) do
                local e = list[(state.page - 1) * 10 + i]
                if e then
                    local stamp = type(date) == "function" and date("%d.%m. %H:%M:%S", e.time) or tostring(e.time)
                    local class = e.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.class] or e.class)
                    row.top:SetText(stamp .. " · " .. NS.EventText(e))
                    row.meta:SetText((e.zone or "") .. (class and " · " .. class or "") .. (e.level and " · " .. e.level or "")
                        .. (e.combat and tr(" · im Kampf", " · in combat") or ""))
                else
                    row.top:SetText(""); row.meta:SetText("")
                end
            end
            empty:SetText(U.HistoryEmptyText(#list == 0, state.query, state.filter))
            empty:SetShown(#list == 0)
        end})
    form:Note({text = function()
        return (state.count or 0) .. tr(" Ereignisse · Seite ", " events · page ") .. state.page .. " / " .. (state.total or 1)
    end})
    form:Buttons({
        {text = t("Zurück", "Previous"), onClick = function() state.page = math.max(1, state.page - 1); page.refresh() end},
        {text = t("Weiter", "Next"), onClick = function() state.page = state.page + 1; page.refresh() end},
        {text = t("Diesen Verlauf löschen", "Clear this history"), onClick = function()
            view:Confirm({
                title = t("Diesen Verlauf löschen", "Clear this history"),
                text = t("Alle aufgezeichneten Ereignisse dieses Charakters werden gelöscht.", "All recorded events of this character are deleted."),
                accept = t("Löschen", "Clear"), variant = "danger",
                onAccept = function()
                    local scope = A.Scope()
                    if scope then NS.App.history.characters[scope] = {} end
                    NS.App.historyVersion = NS.App.historyVersion + 1
                    page.refresh()
                end,
            })
        end},
    })
    page.data = function() page.refresh() end
end

function builders.diagnostics(page, view)
    local form = newForm(page, view)
    local edit
    form:Card(t("Kopierbare Diagnose", "Copyable diagnostics"), t("Text markieren und mit Strg+C kopieren.", "Select the text and copy with Ctrl+C."))
    form:Custom({height = 318,
        build = function(frame, width)
            edit = CreateFrame("EditBox", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
            edit:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -4)
            edit:SetSize(width, 310); edit:SetMultiLine(true); edit:SetAutoFocus(false); edit:SetFontObject("GameFontHighlightSmall")
            edit:SetMaxLetters(10000); edit:SetTextInsets(10, 10, 10, 10)
            T.StyleEditBox(edit)
            edit:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
            page.edit = edit
        end,
        refresh = function(frame, width)
            edit:SetWidth(width)
            if not edit:HasFocus() then edit:SetText(U.DiagnosticText()) end
        end})
    form:Buttons({{text = t("Aktualisieren", "Refresh"), onClick = function() edit:SetText(U.DiagnosticText()) end}})
end

local pages = {
    {key = "general", icon = "settings", title = t("Allgemein", "General"), subtitle = t("Wo Watch beobachtet", "Where Watch looks")},
    {key = "alerts", icon = "bell", title = t("Warnungen", "Alerts"), subtitle = t("Wann und wie Watch warnt", "When and how Watch warns")},
    {key = "display", icon = "layers", title = t("Darstellung", "Display"), subtitle = t("Aussehen und Platz der Banner", "Look and place of the banners")},
    {key = "nearby", icon = "members", title = t("Gegnerliste", "Nearby enemies"), subtitle = t("Die Liste der erkannten Gegner", "The list of detected enemies")},
    {key = "rivals", icon = "pvp", title = t("Rivalen", "Rivals"), subtitle = t("Bekannte Gegner aus ZENIAL Community", "Known enemies from ZENIAL Community")},
    {key = "players", icon = "characters", title = t("Spieler und Gilden", "Players and guilds"), subtitle = t("Ignoriert, mit Notiz oder beobachtet", "Ignored, with a note or watched")},
    {key = "sounds", icon = "note", title = t("Sounds", "Sounds"), subtitle = t("Klänge, Kanäle und eigene Dateien", "Sounds, channels and custom files")},
    {key = "history", icon = "history", title = t("Verlauf", "History"), subtitle = t("Aufgezeichnete Ereignisse", "Recorded events")},
    {key = "diagnostics", icon = "info", title = t("Diagnose", "Diagnostics"), subtitle = t("Zum Kopieren bei Problemen", "To copy when something goes wrong")},
}

---------------------------------------------------------------------------------------------------
-- Window: remembered position and height
---------------------------------------------------------------------------------------------------

-- The settings keep the top-left corner of the window (x from the left, y from the top, both in UIParent units) and its height.
local function windowData(create)
    local db = NS.App and NS.App.db
    if not db then return nil end
    if type(db.window) ~= "table" and create then db.window = {} end
    return type(db.window) == "table" and db.window or nil
end

local function loadPosition()
    local saved = windowData()
    if saved and L.Finite(saved.x) and L.Finite(saved.y) then return "TOPLEFT", "TOPLEFT", saved.x, saved.y end
end

local function savePosition(point, relative, x, y)
    local saved = windowData(true)
    if not saved then return end
    local frame = U.standalone and U.standalone.frame
    local left = frame and frame.GetLeft and frame:GetLeft()
    local top = frame and frame.GetTop and frame:GetTop()
    local screen = UIParent:GetHeight()
    if L.Finite(left) and L.Finite(top) and L.Finite(screen) then saved.x, saved.y = left, top - screen
    elseif point == "TOPLEFT" and relative == "TOPLEFT" and L.Finite(x) and L.Finite(y) then saved.x, saved.y = x, y end
    -- The placement and the height are saved together, as before.
    local height = frame and frame:GetHeight()
    if L.Finite(height) then saved.height = height end
end

local function loadHeight()
    local saved = windowData()
    return saved and saved.height
end

local function saveHeight(height)
    local saved = windowData(true)
    if saved and L.Finite(height) then saved.height = height end
end

---------------------------------------------------------------------------------------------------
-- Views (standalone window and the view embedded in the ZENIAL Community addon manager)
---------------------------------------------------------------------------------------------------

local function spec(owner)
    local list = {}
    for index, page in ipairs(pages) do
        list[index] = {key = page.key, icon = page.icon, title = page.title, subtitle = page.subtitle, build = builders[page.key]}
    end
    return {
        name = "ZenialWatchSettings", label = "Watch", version = version, tr = trans, height = 660, pages = list,
        position = {load = loadPosition, save = savePosition},
        resize = {minHeight = 420, load = loadHeight, save = saveHeight},
        -- A message of one page does not stay on the next.
        onPage = function() if owner.view then owner.view:SetStatus("") end end,
    }
end

function U.Create(parent, embedded)
    local owner = {}
    local view = Window.New(spec(owner), embedded and parent or nil)
    owner.view = view
    U.views[#U.views + 1] = view
    return view
end

function U.Refresh() for _, view in ipairs(U.views) do view:Refresh() end end

-- Called after every scan. The history page filters and formats up to 1,000 events, so it is drawn again only when an
-- event was recorded since it was last drawn; the page's own controls (search, filter, paging, clearing) refresh it directly.
function U.RefreshData()
    for _, view in ipairs(U.views) do
        local key = view:CurrentPage()
        local page = key and view:Page(key)
        if page and page.data and view.frame:IsVisible() and (key ~= "history" or page.seen ~= NS.App.historyVersion) then page.data() end
    end
end

function U.HideAll()
    for _, view in ipairs(U.views) do
        for _, page in ipairs(pages) do
            local built = view:Page(page.key)
            if built and built.form then built.form:ClosePopups(); built.form:ReleaseInput() end
        end
        if not view.embedded then view:Close() end
    end
end

function U.Open(page)
    if NS.Setup and NS.Setup.wizard and NS.Setup.wizard.frame then NS.Setup.wizard.frame:Hide() end
    U.standalone = U.standalone or U.Create(nil, false)
    U.standalone:Open(page or "general")
    return U.standalone
end

function U.Toggle()
    if U.standalone and U.standalone.frame:IsShown() then U.standalone:Close() else U.Open() end
end

-- Opens the history for one player.
function U.Details(name)
    local view = U.Open("history")
    local state = view.history
    if state then
        state.query, state.filter, state.page = name, "all", 1
        view:Refresh()
    end
end
