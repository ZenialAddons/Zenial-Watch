local addonName, NS = ...
local U = {views = {}}
NS.SettingsUI = U
local T, tr, L, A = NS.Theme, NS.Text, NS.Logic, NS.Adapter

-- Standalone window: fixed width (every page is laid out for 552 px), height set by the user.
local WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_MIN_HEIGHT = 850, 660, 420

local titles = {
    general = tr("Allgemein", "General"), alerts = tr("Warnungen", "Alerts"), display = tr("Darstellung", "Display"),
    nearby = tr("Gegnerliste", "Nearby enemies"), rivals = tr("Rivalen", "Rivals"), sounds = tr("Sounds", "Sounds"), history = tr("Verlauf", "History"),
    diagnostics = tr("Diagnose", "Diagnostics"),
}
local order = {"general", "alerts", "display", "nearby", "rivals", "sounds", "history", "diagnostics"}

local function check(key, de, en) return {"check", key, tr(de, en)} end
local function number(key, de, en) return {"number", key, tr(de, en)} end
local function select(key, de, en, options) return {"select", key, tr(de, en), options} end
local function channels() return {{"Master", "Master"}, {"SFX", "SFX"}, {"Dialog", "Dialog"}} end

U.Fonts = {{"standard", tr("Standard", "Standard")}, {"comic", tr("Comic", "Comic")}, {"epic", tr("Episch", "Epic")},
    {"heavy", tr("Kräftig", "Heavy")}}
U.ListModes = {{"auto", tr("Automatisch bei Gegnern", "Automatically with enemies")}, {"always", tr("Immer sichtbar", "Always visible")},
    {"manual", tr("Manuell öffnen", "Open manually")}}
U.NotifyModes = {{"off", tr("Aus", "Off")}, {"seen", tr("Jeden erkannten Gegner", "Every detected enemy")},
    {"target", tr("Nur Gegner, die mich anvisieren", "Only enemies targeting me")}}
U.Specs = {
    general = {
        check("enabled", "Watch aktivieren", "Enable Watch"),
        check("world", "Offene Welt", "Open world"),
        check("battleground", "Schlachtfelder (Erkennung eingeschränkt)", "Battlegrounds (limited detection)"),
        check("arena", "Arenen (Erkennung eingeschränkt)", "Arenas (limited detection)"),
    },
    alerts = {
        check("targetEnabled", "Target-Warnung aktivieren", "Enable targeting alerts"),
        check("targetCombat", "Target auch im Kampf melden", "Target alerts in combat"),
        check("stealthEnabled", "Stealth-Warnung aktivieren", "Enable stealth alerts"),
        check("stealthCombat", "Stealth auch im Kampf melden", "Stealth alerts in combat"),
        check("rogue", "Schurke: Verstohlenheit und Verschwinden", "Rogue: Stealth and Vanish"),
        check("druid", "Druide: Schleichen", "Druid: Prowl"),
        number("repeatSeconds", "Target-Wiederholungsabstand (s)", "Target repeat gap (s)"),
        check("targetGraphics", "Target-Banner anzeigen", "Show target banners"),
        check("stealthGraphics", "Stealth-Banner anzeigen", "Show stealth banners"),
        check("targetChat", "Target im eigenen Chat", "Target in local chat"),
        check("stealthChat", "Stealth im eigenen Chat", "Stealth in local chat"),
        select("groupNotify", "Im Gruppenchat melden", "Announce in group chat", U.NotifyModes),
    },
    display = {
        check("locked", "Banner sperren (entsperrt: Anker zum Verschieben)", "Lock banners (unlocked: anchors to drag)"),
        check("separate", "Getrennte Bannerpositionen", "Separate banner positions"),
        number("duration", "Anzeigedauer (s)", "Display duration (s)"),
        number("bannerScale", "Bannerskalierung", "Banner scale"),
        number("fontSize", "Schriftgröße", "Font size"),
        select("font", "Schriftstil", "Font style", U.Fonts),
        {"color", "targetColor", tr("Target-Farbe", "Target color")},
        {"color", "stealthColor", tr("Stealth-Farbe", "Stealth color")},
        number("x", "Gemeinsam: horizontal", "Shared: horizontal"), number("y", "Gemeinsam: vertikal", "Shared: vertical"),
        number("targetX", "Target: horizontal", "Target: horizontal"), number("targetY", "Target: vertikal", "Target: vertical"),
        number("stealthX", "Stealth: horizontal", "Stealth: horizontal"), number("stealthY", "Stealth: vertikal", "Stealth: vertical"),
    },
    nearby = {
        select("listMode", "Sichtbarkeit", "Visibility", U.ListModes),
        check("listLocked", "Liste sperren (Position und Größe)", "Lock list (position and size)"),
        number("listRows", "Maximale Zeilen", "Maximum rows"),
        number("listWidth", "Listenbreite", "List width"),
        number("listScale", "Listenskalierung", "List scale"),
        number("listHold", "Nicht erfasste Gegner behalten (s)", "Keep unseen enemies (s)"),
        select("listAnchor", "Bezugspunkt", "Anchor",
            {{"TOPLEFT", tr("Oben links", "Top left")}, {"TOPRIGHT", tr("Oben rechts", "Top right")}}),
        number("listX", "Liste: horizontal", "List: horizontal"), number("listY", "Liste: vertikal", "List: vertical"),
    },
}

function U.Build(v, p, specs, start)
    local y = start or 0
    for _, s in ipairs(specs) do
        local kind, key, title = s[1], s[2], s[3]
        if kind == "check" then
            v:Check(p, key, title, 0, y); y = y - 36
        elseif kind == "number" then
            local b = L.Bounds[key]
            local step = (key:find("Scale") or key == "soundPause") and .1 or 1
            v:Number(p, key, title, y, b[1], b[2], step); y = y - 72
        elseif kind == "select" then
            v:Label(p, title, 0, y, 552, 22); v:Dropdown(p, key, 0, y - 26, 552, s[4]); y = y - 68
        elseif kind == "color" then
            v:Label(p, title, 0, y, 300, 26); v:Color(p, key, 330, y, 200); y = y - 42
        end
    end
    return y
end

function U.SoundRows(v, p, y, compact)
    for _, kind in ipairs({"target", "stealth"}) do
        local key = kind
        v:Check(p, key .. "Sound", key == "target" and tr("Target-Sound", "Target sound") or tr("Stealth-Sound", "Stealth sound"), 0, y, nil, 135)
        local dropdown = v:Dropdown(p, key .. "SoundID", 170, y, 280, NS.Sounds.Catalog(v.draft))
        local listen = v:Button(p, tr("Anhören", "Listen"), 462, y, 90, function()
            NS.Sounds.Play(NS.Setup.PreviewConfig(v.draft), key, A.Clock(), true)
            if NS.Sounds.error then v:SetMessage(NS.Sounds.error) end
        end)
        v:AddUpdate(function()
            local enabled = v.draft[key .. "Sound"]
            dropdown:SetEnabled(enabled); listen:SetEnabled(enabled)
        end)
        y = y - 44
        if not compact then
            v:Label(p, tr("Soundkanal", "Sound channel"), 0, y, 150, 24)
            v:Dropdown(p, key .. "Channel", 170, y, 382, channels()); y = y - 44
        end
    end
    v:Number(p, "soundPause", tr("Gemeinsame Soundpause (s)", "Shared sound pause (s)"), y, 0, 10, .1)
    return y - 74
end

local function edit(p, x, y, width, changed)
    local e = CreateFrame("EditBox", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
    e:SetSize(width, 28); e:SetPoint("TOPLEFT", x, y)
    e:SetFontObject("GameFontHighlight"); e:EnableMouse(true)
    e:SetAutoFocus(false); e:SetMaxLetters(160)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    T.StyleEditBox(e)
    if changed then
        e:SetScript("OnTextChanged", function(self, user) if user then changed(self:GetText()) end end)
    end
    return e
end

local builders = {}

function builders.general(v, p)
    local y = U.Build(v, p, U.Specs.general)
    v.statusLabel = v:Label(p, "", 0, y, 552, 60, "GameFontHighlightSmall", "muted")
    -- The two nameplate actions appear only while they can improve detection, directly under the status.
    v.nameplateButton = v:Button(p, tr("Namensplaketten einschalten", "Enable enemy nameplates"), 0, y - 66, 270, function()
        A.EnableNameplates(); NS.App:Changed()
    end)
    v:AddUpdate(function()
        v.nameplateButton:SetShown(not A.Nameplates()); v.nameplateButton:SetEnabled(not A.Combat())
    end)
    v.rangeButton = v:Button(p, tr("Gegner früher erkennen: Reichweite erhöhen", "Detect enemies earlier: raise range"), 0, y - 108, 360, function()
        A.RaiseNameplateRange(); NS.App:Changed()
    end)
    v:AddUpdate(function()
        local range = A.NameplateRange()
        v.rangeButton:SetShown(range ~= nil and range < A.MaxNameplateRange); v.rangeButton:SetEnabled(not A.Combat())
    end)
    v:Button(p, tr("Ersteinrichtung öffnen", "Open setup wizard"), 0, y - 150, 270, function() NS.Setup.Open() end)
    local reset
    reset = v:Button(p, tr("Einstellungen zurücksetzen", "Reset settings"), 0, y - 192, 270, function()
        if not v.resetArmed then
            v.resetArmed = true; reset:SetText(tr("Zurücksetzen bestätigen", "Confirm reset")); return
        end
        v.resetArmed = false
        -- Wizard progress and the window placement are not settings; they survive the reset.
        local setup, window = NS.App.db.setup, NS.App.db.window
        NS.App.db = L.Copy(L.Defaults); NS.App.db.setup, NS.App.db.window = setup, window
        NS.App:Changed(); reset:SetText(tr("Einstellungen zurücksetzen", "Reset settings"))
    end)
    return 480
end

function builders.alerts(v, p) return -U.Build(v, p, U.Specs.alerts) + 20 end

function builders.display(v, p)
    v:Button(p, tr("Target testen", "Test target"), 0, 0, 150, function() NS.Display.Preview(v.draft, "target") end)
    v:Button(p, tr("Stealth testen", "Test stealth"), 158, 0, 150, function() NS.Display.Preview(v.draft, "stealth") end)
    v:Button(p, tr("Banner und Liste positionieren", "Position banners and list"), 316, 0, 236, function() NS.Display.Placement(v) end)
    local y = U.Build(v, p, U.Specs.display, -44)
    return -y + 20
end

function builders.nearby(v, p)
    local y = U.Build(v, p, U.Specs.nearby)
    v:Button(p, tr("Liste öffnen / schließen", "Open / close list"), 0, y, 270, function()
        NS.Display.manual = not NS.Display.manual; NS.Display.RefreshList()
    end)
    v:Label(p, tr("Die Liste wächst mit der Zahl der Gegner bis zur maximalen Zeilenzahl. Die Kopfleiste ziehen verschiebt sie, die Ecke unten rechts ändert Breite und Zeilenzahl; im Kampf mit gebundenen Zeilen bleibt sie fest. „Liste öffnen“ zeigt sie auch ohne Gegner, zum Beispiel zum Platzieren. Linksklick wählt erreichbare Gegner außerhalb des Kampfes, Rechtsklick öffnet deren Verlauf. Ausgegraute Einträge sind vergangene Beobachtungen.",
        "The list grows with the number of enemies up to the maximum rows. Drag the header to move it, the bottom-right corner to change width and rows; in combat with bound rows it stays fixed. “Open list” shows it without enemies too, for example to place it. Left-click targets accessible enemies outside combat, right-click opens their history. Grey rows are past observations."),
        0, y - 44, 552, 96, "GameFontHighlightSmall", "muted")
    return -y + 156
end

-- Page "Rivals": the history comes from ZENIAL Community; without it every control is disabled.
function builders.rivals(v, p)
    local R, controls = NS.Rivalry, {}
    v:Label(p, tr("Nutzt deinen Rivalen-Verlauf aus ZENIAL Community. Davon wird nichts an die Gruppe gesendet.",
        "Uses your rival history from ZENIAL Community. None of it is sent to your group."), 0, 0, 552, 34, "GameFontHighlightSmall", "muted")
    local missing = v:Label(p, tr("Rivalen brauchen ZENIAL Community ab 6.5.0.", "Rivals need ZENIAL Community 6.5.0 or later."),
        0, -36, 552, 22, "GameFontHighlightSmall", "gold")
    local y = -62
    for _, c in ipairs({
        {"rivalList", "Bekannte Gegner in der Liste kennzeichnen", "Mark known enemies in the list"},
        {"rivalNemesis", "Warnung bei Erzfeind", "Alert for your nemesis"},
        {"rivalRival", "Warnung bei Rivalen", "Alert for rivals"},
        {"rivalRevenge", "Warnung bei offener Revanche", "Alert when revenge is open"},
    }) do
        controls[#controls + 1] = v:Check(p, c[1], tr(c[2], c[3]), 0, y); y = y - 36
    end
    v:Label(p, tr("Je Spieler höchstens eine Warnung in 5 Minuten. Im Kampf wird nicht gewarnt.",
        "At most one alert per player in 5 minutes. No alerts in combat."), 0, y, 552, 34, "GameFontHighlightSmall", "muted")
    y = y - 40
    local sound = v:Check(p, "rivalSound", tr("Rivalen-Sound", "Rival sound"), 0, y, nil, 135)
    local dropdown = v:Dropdown(p, "rivalSoundID", 170, y, 280, NS.Sounds.Catalog(v.draft))
    local listen = v:Button(p, tr("Anhören", "Listen"), 462, y, 90, function()
        NS.Sounds.Play(v.draft, "rival", A.Clock(), true)
        if NS.Sounds.error then v:SetMessage(NS.Sounds.error) end
    end)
    y = y - 44
    local tests = {}
    for i, mark in ipairs({"nemesis", "rival", "revenge"}) do
        local label = ({nemesis = tr("Erzfeind testen", "Test nemesis"), rival = tr("Rivale testen", "Test rival"),
            revenge = tr("Revanche testen", "Test revenge")})[mark]
        tests[i] = v:Button(p, label, (i - 1) * 188, y, 176, function() NS.Display.Preview(v.draft, "rival", mark) end)
    end
    y = y - 44
    v:Label(p, tr("Vorschau der Liste", "List preview"), 0, y, 552, 20, "GameFontHighlightSmall", "gold")
    y = y - 24
    local samples = {
        {name = tr("Testgegner Eins", "Test enemy one"), level = 60, class = "WARRIOR", mark = "nemesis", balance = "2 : 7",
            status = NS.Labels.target, targeting = true},
        {name = tr("Testgegner Zwei", "Test enemy two"), level = 58, class = "ROGUE", mark = "rival", balance = "4 : 3",
            status = NS.Labels.notTarget},
    }
    v.samples = {}
    for i, sample in ipairs(samples) do
        local row = NS.Display.CreateSampleRow(p)
        row:SetPoint("TOPLEFT", p, "TOPLEFT", 0, y - (i - 1) * 44)
        v.samples[i] = row
    end
    local available
    v:AddUpdate(function()
        available = R.Available()
        missing:SetShown(not available)
        for _, c in ipairs(controls) do c:SetEnabled(available) end
        sound:SetEnabled(available)
        local on = available and v.draft.rivalSound == true
        dropdown:SetEnabled(on); listen:SetEnabled(on)
        for _, b in ipairs(tests) do b:SetEnabled(available) end
        for i, row in ipairs(v.samples) do NS.Display.SetSampleRow(row, samples[i], v.draft.rivalList == true) end
    end)
    -- Scans call this while the page is open, so a Community that loads later enables the controls.
    v.rivalCheck = function() if available ~= R.Available() then v:Refresh() end end
    return -y + 2 * 44 + 20
end

function builders.sounds(v, p)
    local y = U.SoundRows(v, p, 0, false)
    v:Label(p, tr("Eigene Dateien: Interface\\ZenialSounds\\ · WAV, OGG oder MP3. Nach neuen Dateien WoW neu starten.",
        "Custom files: Interface\\ZenialSounds\\ · WAV, OGG or MP3. Restart WoW after adding files."), 0, y, 552, 50, "GameFontHighlightSmall", "muted")
    local name = edit(p, 0, y - 58, 200)
    local file = edit(p, 214, y - 58, 338)
    v.soundName = name; v.soundFile = file
    name:SetText(tr("Soundname", "Sound name")); file:SetText("warning.wav")
    v:Button(p, tr("Sound hinzufügen", "Add sound"), 0, y - 96, 200, function()
        if NS.Sounds.Add(NS.App.db, name:GetText(), file:GetText()) then
            NS.App:Changed(); v:Rebuild("sounds")
        else
            v:SetMessage(tr("Name, relativen Dateipfad und Limit von 50 Sounds prüfen.", "Check name, relative file path and 50-sound limit."))
        end
    end)
    y = y - 140
    for _, item in ipairs(v.draft.customSounds) do
        local id = item.id
        v:Label(p, item.name .. " · " .. item.file, 0, y, 392, 28)
        v:Button(p, tr("Entfernen", "Remove"), 410, y, 142, function()
            NS.Sounds.Remove(NS.App.db, id); NS.App:Changed(); v:Rebuild("sounds")
        end)
        y = y - 36
    end
    return -y + 30
end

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

function builders.history(v, p)
    v:Check(p, "historyEnabled", tr("Ereignisse aufzeichnen", "Record events"), 0, 0)
    v:Label(p, tr("7 Tage · maximal 1.000 Ereignisse je Charakter. Ausgabe und Aufzeichnung sind unabhängig.",
        "7 days · up to 1,000 events per character. Recording is independent of output."), 0, -38, 552, 38, "GameFontHighlightSmall", "muted")
    v:Label(p, tr("Spieler suchen", "Search players"), 0, -82, 310, 18, "GameFontHighlightSmall", "muted")
    v.search = edit(p, 0, -104, 310, function(value) v.query = value; v.historyPage = 1; v:RefreshData() end)
    v.search:SetText(v.query or "")
    v:Dropdown(p, "historyFilter", 326, -104, 226,
        {{"all", tr("Alle Ereignisse", "All events")}, {"target", tr("Target", "Target")}, {"stealth", tr("Stealth", "Stealth")}},
        function() return v.filter or "all" end,
        function(value) v.filter = value; v.historyPage = 1; v:RefreshData() end)
    v.historyRows = {}
    for i = 1, 10 do v.historyRows[i] = v:Label(p, "", 0, -136 - (i - 1) * 54, 552, 48, "GameFontHighlightSmall") end
    v.historyEmpty = p:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    v.historyEmpty:SetPoint("TOPLEFT", 0, -140); v.historyEmpty:SetSize(552, 120); v.historyEmpty:SetJustifyH("CENTER")
    v.historyEmpty:SetJustifyV("MIDDLE"); v.historyEmpty:SetWordWrap(true); v.historyEmpty:Hide()
    v.historyCount = v:Label(p, "", 0, -684, 552, 24, "GameFontHighlightSmall", "muted")
    v:Button(p, tr("Zurück", "Previous"), 0, -718, 120, function()
        v.historyPage = math.max(1, (v.historyPage or 1) - 1); v:RefreshData()
    end)
    v:Button(p, tr("Weiter", "Next"), 130, -718, 120, function()
        v.historyPage = (v.historyPage or 1) + 1; v:RefreshData()
    end)
    local clear
    clear = v:Button(p, tr("Diesen Verlauf löschen", "Clear this history"), 280, -718, 272, function()
        if not v.clearArmed then
            v.clearArmed = true; clear:SetText(tr("Löschen bestätigen", "Confirm clear")); return
        end
        v.clearArmed = false
        local scope = A.Scope()
        if scope then NS.App.history.characters[scope] = {} end
        NS.App.historyVersion = NS.App.historyVersion + 1
        clear:SetText(tr("Diesen Verlauf löschen", "Clear this history")); v:RefreshData()
    end)
    return 770
end

-- The version comes from the TOC, so the diagnostics cannot disagree with the installed addon.
local function version()
    local get = type(C_AddOns) == "table" and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local ok, value = pcall(get, addonName, "Version")
    return ok and type(value) == "string" and value ~= "" and value or "?"
end

function U.DiagnosticText()
    local app = NS.App
    return table.concat({
        "ZENIAL Watch " .. version(), app.status,
        tr("Namensplaketten: ", "Nameplates: ") .. (A.Nameplates() and tr("An", "On") or tr("Aus", "Off")),
        tr("Target-Ereignisse: ", "Target events: ") .. app.counts.target,
        tr("Stealth-Ereignisse: ", "Stealth events: ") .. app.counts.stealth,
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

function builders.diagnostics(v, p)
    v:Label(p, tr("Kopierbare Diagnose", "Copyable diagnostics"), 0, 0, 552, 24, "GameFontNormalLarge", "gold")
    v:Label(p, tr("Text markieren und mit Strg+C kopieren.", "Select the text and copy with Ctrl+C."), 0, -34, 552, 24, "GameFontHighlightSmall", "muted")
    local e = edit(p, 0, -68, 552)
    e:SetHeight(230); e:SetMultiLine(true); e:SetMaxLetters(10000); e:SetTextInsets(10, 10, 10, 10)
    e:SetText(U.DiagnosticText()); v.diagnostic = e
    v:Button(p, tr("Aktualisieren", "Refresh"), 0, -314, 180, function() e:SetText(U.DiagnosticText()) end)
    return 366
end

-- Keep the rail outside the clipped viewport; an unnamed Blizzard scroll template
-- did not provide a visible scroll bar in the user's Forever client.
function U.ScrollBar(scroll, step)
    T.StyleScroll(scroll)
    -- StyleScroll brings its own inner slider for scroll frames without a rail. Here the rail is the only bar.
    if scroll.zenialScrollBar then scroll.zenialScrollBar:Hide(); scroll.zenialScrollBar = nil end
    local rail = CreateFrame("Frame", nil, scroll:GetParent(), BackdropTemplateMixin and "BackdropTemplate" or nil)
    rail:SetWidth(16); rail:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0); rail:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 0)
    rail:SetFrameLevel(scroll:GetFrameLevel() + 3); T.Panel(rail, "inset")
    local bar = CreateFrame("Slider", nil, rail)
    bar:SetPoint("TOPLEFT", 2, -16); bar:SetPoint("BOTTOMRIGHT", -2, 16)
    bar:SetOrientation("VERTICAL"); bar:EnableMouse(true); bar:SetValueStep(1)
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    T.Tint(thumb, "SetColorTexture", "gold"); thumb:SetSize(10, 24); bar:SetThumbTexture(thumb)
    local up = CreateFrame("Button", nil, rail)
    up:SetSize(16, 16); up:SetPoint("TOP")
    up:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up")
    up:SetHighlightTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Highlight", "ADD")
    local down = CreateFrame("Button", nil, rail)
    down:SetSize(16, 16); down:SetPoint("BOTTOM")
    down:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
    down:SetHighlightTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Highlight", "ADD")
    local updating = false
    local function refresh()
        if updating then return end
        updating = true
        local maximum = math.max(0, scroll:GetVerticalScrollRange() or 0)
        local current = scroll:GetVerticalScroll() or 0
        local value = math.max(0, math.min(maximum, current))
        if value ~= current then scroll:SetVerticalScroll(value) end
        bar:SetMinMaxValues(0, maximum); bar:SetValue(value)
        local viewport = math.max(1, scroll:GetHeight())
        local track = math.max(1, viewport - 32)
        thumb:SetHeight(math.min(track, math.max(18, track * viewport / (viewport + maximum))))
        up:SetEnabled(value > 0); down:SetEnabled(value < maximum)
        up:SetAlpha(value > 0 and 1 or .3); down:SetAlpha(value < maximum and 1 or .3)
        rail:SetShown(scroll:IsShown() and maximum > 0)
        updating = false
    end
    local function move(value)
        scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, value)))
        refresh()
    end
    bar:SetScript("OnValueChanged", function(_, value) if not updating then move(value) end end)
    up:SetScript("OnClick", function() move((scroll:GetVerticalScroll() or 0) - step) end)
    down:SetScript("OnClick", function() move((scroll:GetVerticalScroll() or 0) + step) end)
    local function wheel(_, delta) move((scroll:GetVerticalScroll() or 0) - delta * step) end
    scroll:EnableMouseWheel(true); scroll:SetScript("OnMouseWheel", wheel)
    bar:EnableMouseWheel(true); bar:SetScript("OnMouseWheel", wheel)
    scroll:HookScript("OnVerticalScroll", refresh); scroll:HookScript("OnScrollRangeChanged", refresh)
    scroll:HookScript("OnSizeChanged", refresh); scroll:HookScript("OnShow", refresh)
    scroll:HookScript("OnHide", function() rail:Hide() end)
    scroll.zenialScrollbar = {rail = rail, slider = bar, thumb = thumb, up = up, down = down}
    scroll.RefreshScrollbar = refresh
    refresh()
end

---------------------------------------------------------------------------------------------------
-- Standalone window: remembered position and height
---------------------------------------------------------------------------------------------------

local function windowHeight(value)
    local screen = UIParent:GetHeight()
    local maximum = L.Finite(screen) and math.max(WINDOW_MIN_HEIGHT, screen - 40) or WINDOW_HEIGHT
    return math.max(WINDOW_MIN_HEIGHT, math.min(maximum, L.Finite(value) and value or WINDOW_HEIGHT))
end

local function placeWindow(f)
    local saved = NS.App.db.window
    f:SetSize(WINDOW_WIDTH, windowHeight(saved and saved.height))
    f:ClearAllPoints()
    if saved and saved.x and saved.y then
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", saved.x, saved.y)
    else
        f:SetPoint("CENTER")
    end
end

-- Saved by the top-left corner, so a taller window grows downwards from where it stands.
local function saveWindow(f)
    local saved = NS.App.db.window or {}
    local left, top, screen = f:GetLeft(), f:GetTop(), UIParent:GetHeight()
    if L.Finite(left) and L.Finite(top) and L.Finite(screen) then saved.x, saved.y = left, top - screen end
    saved.height = f:GetHeight()
    NS.App.db.window = saved
end

local function standaloneWindow(f)
    f:SetFrameStrata("DIALOG"); f:SetClampedToScreen(true); f:EnableMouse(true)
    f:SetMovable(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- The position lives in the addon's settings; the client must not restore its own copy.
        if self.SetUserPlaced then self:SetUserPlaced(false) end
        saveWindow(self)
    end)
    T.Shell(f)
    placeWindow(f)
    local startHeight
    f.sizeGrip = NS.Widgets.SizeGrip(f, function()
        saveWindow(f); placeWindow(f)
        startHeight = f:GetHeight()
    end, function(_, dy)
        if L.Finite(dy) then f:SetHeight(windowHeight(startHeight + dy)) end
    end, function() saveWindow(f) end)
    f.sizeGrip:SetPoint("BOTTOMRIGHT", -8, 8)
    NS.Widgets.Tip(f.sizeGrip, "Ziehen: Fensterhöhe", "Drag: window height")
    UISpecialFrames[#UISpecialFrames + 1] = "ZenialWatchSettings"
end

---------------------------------------------------------------------------------------------------
-- Views (standalone window and the panel embedded in the ZENIAL Community addon manager)
---------------------------------------------------------------------------------------------------

function U.Create(parent, embedded)
    local f = CreateFrame("Frame", not embedded and "ZenialWatchSettings" or nil, parent or UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if embedded then f:SetAllPoints(parent) else standaloneWindow(f) end
    local v = NS.ConfigWizard.New({store = {}})
    v.frame = f; v.embedded = embedded; v.draft = NS.App.db; v.query = ""; v.filter = "all"
    function v:SetMessage(message) self.message:SetText(message or "") end
    function v:Changed() NS.App.db = self.draft; NS.App:Changed() end
    v.message = T.Text(f, "", "GameFontHighlightSmall", "muted")
    v.message:SetPoint("BOTTOMLEFT", embedded and 16 or 164, 14); v.message:SetWidth(552)
    if not embedded then
        local heading = T.Text(f, "ZENIAL WATCH", "GameFontNormalLarge", "gold")
        heading:SetPoint("TOPLEFT", 20, -20)
        v.close = NS.Widgets.CloseButton(f, function() f:Hide() end)
    end
    v.nav = {}
    for i, key in ipairs(order) do
        local id = key
        -- Eight pages: narrower buttons keep the row as wide as the seven before it.
        local b = T.Button(f, titles[key], embedded and 80 or 130, 30, function() v:SelectPage(id) end, "secondary")
        if embedded then b:SetPoint("TOPLEFT", 12 + (i - 1) * 85, -8)
        else b:SetPoint("TOPLEFT", 18, -64 - (i - 1) * 36) end
        v.nav[key] = b
    end
    local scroll = CreateFrame("ScrollFrame", nil, f)
    v.scroll = scroll
    scroll:SetPoint("TOPLEFT", embedded and 16 or 164, embedded and -46 or -64); scroll:SetPoint("BOTTOMRIGHT", -44, 46)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(576, 500); scroll:SetScrollChild(content); v.content = content
    U.ScrollBar(scroll, 40)

    function v:Rebuild(id)
        if self.pages[id] then self.pages[id]:Hide(); self.pages[id] = nil end
        self:SelectPage(id)
    end
    function v:SelectPage(id)
        self:CloseTransient(); self.index = id; self.draft = NS.App.db
        for _, page in pairs(self.pages) do page:Hide() end
        if not self.pages[id] then
            self.updates[id] = {}
            local p = CreateFrame("Frame", nil, self.content)
            p:SetPoint("TOPLEFT", 12, -12); p:SetWidth(552)
            self.pages[id] = p; p.height = builders[id](self, p); p:SetHeight(p.height)
        end
        self.pages[id]:Show(); self.content:SetHeight(self.pages[id].height + 24); self.scroll:SetVerticalScroll(0)
        self.scroll:UpdateScrollChildRect(); self.scroll:RefreshScrollbar()
        for key, b in pairs(self.nav) do T.SetSelected(b, key == id) end
        self:Refresh()
    end
    function v:RefreshData()
        if self.index == "rivals" and self.rivalCheck then self.rivalCheck() end
        if self.index == "general" and self.statusLabel then
            local range = A.NameplateRange()
            self.statusLabel:SetText(NS.App.status .. "\n"
                .. (A.Nameplates() and tr("Namensplaketten aktiv.", "Nameplates enabled.") or tr("Namensplaketten aus: Gegner können fehlen.", "Nameplates off: enemies may be missed."))
                .. (range and tr(" Reichweite: ", " Range: ") .. range or ""))
        end
        if self.index ~= "history" or not self.historyRows then return end
        self.historySeen = NS.App.historyVersion
        local rows = NS.History.Filter(NS.App.history, A.Scope(), self.query, self.filter)
        local total = math.max(1, math.ceil(#rows / 10))
        self.historyPage = math.min(self.historyPage or 1, total)
        for i, label in ipairs(self.historyRows) do
            local e = rows[(self.historyPage - 1) * 10 + i]
            if e then
                local stamp = type(date) == "function" and date("%d.%m. %H:%M:%S", e.time) or tostring(e.time)
                local class = e.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.class] or e.class)
                label:SetText(stamp .. " · " .. NS.EventText(e) .. "\n" .. (e.zone or "") .. (class and " · " .. class or "")
                    .. (e.level and " · " .. e.level or "") .. (e.combat and tr(" · im Kampf", " · in combat") or ""))
            else
                label:SetText("")
            end
        end
        self.historyCount:SetText(#rows .. tr(" Ereignisse · Seite ", " events · page ") .. self.historyPage .. " / " .. total)
        self.historyEmpty:SetText(U.HistoryEmptyText(#rows == 0, self.query, self.filter))
        self.historyEmpty:SetShown(#rows == 0)
    end
    function v:Refresh()
        self.draft = NS.App.db
        for _, update in ipairs(self.updates[self.index] or {}) do update() end
        self:RefreshData()
    end
    f:SetScript("OnShow", function() v:Refresh() end)
    f:SetScript("OnHide", function() v:CloseTransient(); v.resetArmed = false; v.clearArmed = false end)
    U.views[#U.views + 1] = v
    v:SelectPage("general"); f:Hide()
    return v
end

function U.Refresh() for _, v in ipairs(U.views) do v:Refresh() end end

-- Called after every scan. The history page filters and formats up to 1,000 events, so it is
-- rebuilt only when an event was recorded since it was last drawn; the page's own controls
-- (search, filter, paging, clearing) call the view directly.
function U.RefreshData()
    for _, v in ipairs(U.views) do
        if v.frame:IsVisible() and (v.index ~= "history" or v.historySeen ~= NS.App.historyVersion) then v:RefreshData() end
    end
end

function U.HideAll()
    for _, v in ipairs(U.views) do
        v:CloseTransient()
        if not v.embedded then v.frame:Hide() end
    end
end

function U.Open(page)
    if NS.Setup and NS.Setup.wizard and NS.Setup.wizard.frame then NS.Setup.wizard.frame:Hide() end
    U.standalone = U.standalone or U.Create(nil, false)
    U.standalone:SelectPage(page or "general"); U.standalone.frame:Show()
    return U.standalone
end

function U.Toggle()
    if U.standalone and U.standalone.frame:IsShown() then U.standalone.frame:Hide() else U.Open() end
end

function U.Details(name)
    local v = U.Open("history")
    v.query = name; v.filter = "all"; v.historyPage = 1; v.search:SetText(name); v:RefreshData()
end
