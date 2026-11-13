local _,NS=...
local S={}; NS.Setup=S
local W,L,U,tr=NS.ConfigWizard,NS.Logic,NS.SettingsUI,NS.Text
-- Only wizard-owned basic keys are committed. Concurrent edits to advanced options survive.
local keys={"targetEnabled","stealthEnabled","rogue","druid","targetCombat","stealthCombat","world","battleground","arena",
    "separate","x","y","targetX","targetY","stealthX","stealthY","bannerScale","duration","fontSize","font","targetColor","stealthColor",
    "listMode","listRows","listWidth","listScale","listAnchor","listX","listY","targetSound","stealthSound","targetSoundID","stealthSoundID",
    "soundPause","historyEnabled","targetChat","stealthChat"}
local function sanitize(raw,current)
    local combined=L.Copy(current)
    if type(raw)=="table" then for _,key in ipairs(keys) do if raw[key]~=nil then combined[key]=L.Copy(raw[key]) end end end
    combined=L.Sanitize(combined);local out={}
    for _,key in ipairs(keys) do out[key]=combined[key] end
    -- Sound catalog helpers need custom entries without committing them from a wizard draft.
    out.customSounds=L.Copy(current.customSounds);return out
end
function S.PreviewConfig(draft)
    local combined=L.Copy(NS.App.db)
    for _,key in ipairs(keys) do if draft[key]~=nil then combined[key]=L.Copy(draft[key]) end end
    return L.Sanitize(combined)
end
function S.Busy()
    for _,v in ipairs(U.views) do if v.frame:IsVisible() then return true end end
    for _,name in ipairs({"ZenialClassFramesWindow","ZenialCritSettings","ZenialGunSoundWindow","ZenialDevLoggerWindow","ZenialGunSoundDebugWindow"}) do
        local window=_G[name];if window and window:IsVisible() then return true end
    end
    local community=_G.ZenialCommunity
    return community and community.UI and community.UI.frame and community.UI.frame:IsShown()
end
function S.Initialize(fresh)
    if S.wizard then return end
    local db=NS.App.db;db.setup=W.Store(db.setup,fresh)
    if db.setup.layoutVersion~=2 then
        local remap={1,2,3,8,4,5,6,7,8,9}
        if type(db.setup.draft)=="table" then db.setup.step=remap[db.setup.step] or 1 end
        db.setup.layoutVersion=2
    end
    local pages={}
    local function page(de,en,dde,den,build)pages[#pages+1]={title=tr(de,en),description=tr(dde,den),build=build}end
    page("Willkommen bei ZENIAL Watch","Welcome to ZENIAL Watch",
        "Watch warnt, wenn ein erreichbarer Gegner dich anvisiert oder eine Tarnfähigkeit aktiviert. Die Liste zeigt beobachtete Gegner; der Verlauf hält Ereignisse fest.",
        "Watch warns when an accessible enemy targets you or activates stealth. The list shows observed enemies; history keeps their events.",function(v,p)
        v:Label(p,tr("Bereits unsichtbare oder nicht erreichbare Spieler werden nicht automatisch erkannt. Geschützte Spieldaten können fehlen, besonders im instanzierten PvP.",
            "Already invisible or inaccessible players are not automatically detected. Protected game data may be unavailable, especially in instanced PvP."),0,0,552,85)
        v:Label(p,tr("Die Standardwerte laufen bereits. „Fertig“ übernimmt deine Auswahl. /zwatch config öffnet diesen Assistenten erneut.",
            "Defaults are already active. Finish applies your choices. /zwatch config reopens this wizard."),0,-104,552,80,"GameFontHighlightSmall","muted")
    end)
    page("Deine Warnungen","Your alerts","Wähle Warnarten und Tarnklassen. Target meldet standardmäßig nur außer Kampf, Stealth auch im Kampf.",
        "Choose alert types and stealth classes. Target alerts default to outside combat, stealth alerts also run in combat.",function(v,p)
        v:Check(p,"targetEnabled",tr("Target-Warnung","Target alert"),0,0,nil,230)
        v:Check(p,"stealthEnabled",tr("Stealth-Warnung","Stealth alert"),280,0,nil,240)
        v:Check(p,"rogue",tr("Schurke: Stealth / Vanish","Rogue: Stealth / Vanish"),0,-44,nil,235)
        v:Check(p,"druid",tr("Druide: Schleichen","Druid: Prowl"),280,-44,nil,240)
        v:Check(p,"targetCombat",tr("Target auch im Kampf","Target in combat"),0,-88,nil,235)
        v:Check(p,"stealthCombat",tr("Stealth auch im Kampf","Stealth in combat"),280,-88,nil,240)
        v:Label(p,tr("Ein Gegner muss angreifbar sein. Duellgegner zählen dazu. Neue Gegner erscheinen still in der Liste.",
            "An enemy must be attackable. Duel opponents are included. New enemies appear silently in the list."),0,-150,552,66,"GameFontHighlightSmall","muted")
    end)
    page("Einsatzgebiete und Namensplaketten","Areas and nameplates",
        "Namensplaketten erweitern die Erkennung. Ohne sie bleiben Target, Fokus und Mouseover. Dungeons und Raids sind ausgeschlossen.",
        "Nameplates expand detection. Without them, target, focus and mouseover remain. Dungeons and raids are excluded.",function(v,p)
        v:Check(p,"world",tr("Offene Welt","Open world"),0,0)
        v:Check(p,"battleground",tr("Schlachtfelder (eingeschränkt)","Battlegrounds (limited)"),0,-36)
        v:Check(p,"arena",tr("Arenen (eingeschränkt)","Arenas (limited)"),0,-72)
        local status=v:Label(p,"",0,-124,552,52,"GameFontHighlightSmall","muted")
        local enable=v:Button(p,tr("Namensplaketten einschalten","Enable nameplates"),0,-190,330,function()NS.Adapter.EnableNameplates();v:Changed()end)
        v.nameplateButton=enable
        v:AddUpdate(function()
            local enabled=NS.Adapter.Nameplates()
            status:SetText(enabled and tr("Gegnerische Namensplaketten sind eingeschaltet.","Enemy nameplates are enabled.") or tr("Namensplaketten sind aus. Gegner können fehlen.","Nameplates are off. Enemies may be missed."))
            enable:SetShown(not enabled);enable:SetEnabled(not NS.Adapter.Combat())
        end)
    end)
    page("Banner gestalten","Style your banners","Farbe, Schrift und Größe sind anpassbar. Jede Warnung zeigt den Spielernamen und das beobachtete Ereignis.",
        "Customize color, font and size. Each alert shows the player name and observed event.",function(v,p)
        v:Label(p,tr("Target-Farbe","Target color"),0,0,245,26);v:Color(p,"targetColor",270,0,260)
        v:Label(p,tr("Stealth-Farbe","Stealth color"),0,-42,245,26);v:Color(p,"stealthColor",270,-42,260)
        v:Dropdown(p,"font",0,-88,260,U.Fonts)
        v:Button(p,tr("Vorschau testen","Test preview"),280,-88,250,function()NS.Display.Preview(S.PreviewConfig(v.draft),"target");NS.Display.Preview(S.PreviewConfig(v.draft),"stealth")end)
        v:Number(p,"bannerScale",tr("Bannergröße","Banner scale"),-142,.6,2,.1)
        v:Number(p,"duration",tr("Anzeigedauer (s)","Display duration (s)"),-214,1,15,1)
    end)
    page("Deine Gegnerliste","Your enemy list","Die Liste ist ein eigener verschiebbarer Bereich und wächst mit der Zahl der Gegner. Nicht mehr erfasste Gegner bleiben kurz ausgegraut und zeigen eine vergangene Beobachtung.",
        "The list has its own movable area and grows with the number of enemies. Unseen enemies briefly remain grey, showing a past observation.",function(v,p)
        v:Dropdown(p,"listMode",0,0,552,U.ListModes)
        v:Number(p,"listRows",tr("Maximale Zeilen","Maximum rows"),-56,3,20,1)
        v:Number(p,"listWidth",tr("Listenbreite","List width"),-134,260,600,10)
    end)
    page("Deine Sounds","Your sounds","Wähle je Warnart einen Klang oder schalte ihn aus. Stealth darf Target unterbrechen. Eigene Dateien und Soundkanäle findest du später in den Sounds-Einstellungen.",
        "Choose a sound per alert or disable it. Stealth may interrupt target audio. Custom files and channels are in the full Sound settings.",function(v,p)
        U.SoundRows(v,p,0,true)
    end)
    page("Verlauf und eigener Chat","History and local chat","Der Verlauf speichert erkannte Ereignisse unabhängig von Banner und Sound: sieben Tage, maximal 1.000 je Charakter. Chatmeldungen bleiben ausschließlich bei dir.",
        "History records observed events independently of banners and sounds: seven days, up to 1,000 per character. Chat messages are local only.",function(v,p)
        v:Check(p,"historyEnabled",tr("Ereignisverlauf speichern","Save event history"),0,0)
        v:Check(p,"targetChat",tr("Target zusätzlich im eigenen Chat","Target alerts in local chat"),0,-52)
        v:Check(p,"stealthChat",tr("Stealth zusätzlich im eigenen Chat","Stealth alerts in local chat"),0,-104)
    end)
    page("Test und Positionen","Test and positions","Teste beide Warnarten und platziere Banner und Gegnerliste hier. Vorschauen erzeugen keine Einträge in Gegnerliste oder Verlauf.",
        "Test both alert types and place the displays. Previews create no entries in the enemy list or history.",function(v,p)
        v:Check(p,"separate",tr("Getrennte Positionen für Target und Stealth","Separate target and stealth positions"),0,0,function()NS.Display.EndPlacement()end)
        v:Button(p,tr("Target testen","Test target"),0,-48,260,function()NS.Display.Preview(S.PreviewConfig(v.draft),"target")end)
        v:Button(p,tr("Stealth testen","Test stealth"),282,-48,260,function()NS.Display.Preview(S.PreviewConfig(v.draft),"stealth")end)
        v.placementButton=v:Button(p,tr("Banner und Liste positionieren","Position banners and list"),0,-96,360,function()NS.Display.Placement(v)end)
        v:Label(p,tr("Mit /zwatch unlock verschiebst du später die Banner, /zwatch lock sperrt sie wieder. Die Gegnerliste ziehst du an ihrer Kopfleiste; /zwatch list zeigt sie auch ohne Gegner.",
            "Use /zwatch unlock to move the banners later and /zwatch lock to lock them again. Drag the enemy list by its header; /zwatch list shows it without enemies too."),0,-150,552,66,"GameFontHighlightSmall","muted")
    end)
    page("ZENIAL Watch ist bereit","ZENIAL Watch is ready","Prüfe deine Auswahl. „Fertig“ speichert die accountweiten Einstellungen. Alle weiteren Regler findest du jederzeit unter /zwatch.",
        "Review your choices. Finish saves account-wide settings. All additional controls are available through /zwatch.",function(v,p)
        local summary=v:Label(p,"",0,0,552,220)
        v:AddUpdate(function()
            local function on(b)return b and tr("An","On") or tr("Aus","Off")end
            summary:SetText(table.concat({"Target: "..on(v.draft.targetEnabled).." · "..(v.draft.targetCombat and tr("auch im Kampf","also in combat") or tr("außer Kampf","outside combat")),
                "Stealth: "..on(v.draft.stealthEnabled).." · "..(v.draft.stealthCombat and tr("auch im Kampf","also in combat") or tr("außer Kampf","outside combat")),
                tr("Offene Welt / Schlachtfeld / Arena: ","World / battleground / arena: ")..on(v.draft.world).." / "..on(v.draft.battleground).." / "..on(v.draft.arena),
                tr("Liste: ","List: ")..v.draft.listRows..tr(" Zeilen"," rows"),
                tr("Sounds Target / Stealth: ","Target / stealth sounds: ")..on(v.draft.targetSound).." / "..on(v.draft.stealthSound),
                tr("Verlauf: ","History: ")..on(v.draft.historyEnabled)},"\n\n"))
        end)
    end)
    local heights={196,228,228,284,202,164,144,224,232}
    for i,definition in ipairs(pages) do definition.height=heights[i] end
    S.wizard=W.New({title="ZENIAL WATCH",steps=pages,store=db.setup,
        capture=function()return sanitize(nil,NS.App.db)end,sanitize=sanitize,
        apply=function(draft)for _,key in ipairs(keys)do NS.App.db[key]=L.Copy(draft[key])end;NS.App:Changed()end,
        beforeShow=U.HideAll,closeTransient=NS.Display.EndPlacement,
        busy=S.Busy})
end
function S.Open()if S.wizard then return S.wizard:Open(false)end end
function S.Schedule()if S.wizard then S.wizard:Schedule()end end
