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
    local function toggle(form,key,de,en,extra)
        local spec={key=key,label=tr(de,en)}
        for k,value in pairs(extra or {})do spec[k]=value end
        return form:Toggle(spec)
    end
    local function note(form,de,en)form:Note({text=tr(de,en)})end
    local function slider(form,key,de,en,minimum,maximum,step)
        return form:Slider({key=key,label=tr(de,en),min=minimum,max=maximum,step=step,live=true,format=step<1 and "%.1f" or nil})
    end
    local function summaryText(v)
        local function on(b)return b and tr("An","On") or tr("Aus","Off")end
        return table.concat({"Target: "..on(v.draft.targetEnabled).." · "..(v.draft.targetCombat and tr("auch im Kampf","also in combat") or tr("außer Kampf","outside combat")),
            "Stealth: "..on(v.draft.stealthEnabled).." · "..(v.draft.stealthCombat and tr("auch im Kampf","also in combat") or tr("außer Kampf","outside combat")),
            tr("Offene Welt / Schlachtfeld / Arena: ","World / battleground / arena: ")..on(v.draft.world).." / "..on(v.draft.battleground).." / "..on(v.draft.arena),
            tr("Liste: ","List: ")..v.draft.listRows..tr(" Zeilen"," rows"),
            tr("Sounds Target / Stealth: ","Target / stealth sounds: ")..on(v.draft.targetSound).." / "..on(v.draft.stealthSound),
            tr("Verlauf: ","History: ")..on(v.draft.historyEnabled)},"\n\n")
    end
    page("Willkommen bei ZENIAL Watch","Welcome to ZENIAL Watch",
        "Watch warnt, wenn ein erreichbarer Gegner dich anvisiert oder eine Tarnfähigkeit aktiviert. Die Liste zeigt beobachtete Gegner; der Verlauf hält Ereignisse fest.",
        "Watch warns when an accessible enemy targets you or activates stealth. The list shows observed enemies; history keeps their events.",function(form)
        note(form,"Bereits unsichtbare oder nicht erreichbare Spieler werden nicht automatisch erkannt. Geschützte Spieldaten können fehlen, besonders im instanzierten PvP.",
            "Already invisible or inaccessible players are not automatically detected. Protected game data may be unavailable, especially in instanced PvP.")
        note(form,"Die Standardwerte laufen bereits. „Fertig“ übernimmt deine Auswahl. /zwatch config öffnet diesen Assistenten erneut.",
            "Defaults are already active. Finish applies your choices. /zwatch config reopens this wizard.")
    end)
    page("Deine Warnungen","Your alerts","Wähle Warnarten und Tarnklassen. Target meldet standardmäßig nur außer Kampf, Stealth auch im Kampf.",
        "Choose alert types and stealth classes. Target alerts default to outside combat, stealth alerts also run in combat.",function(form)
        toggle(form,"targetEnabled","Target-Warnung","Target alert")
        toggle(form,"stealthEnabled","Stealth-Warnung","Stealth alert")
        toggle(form,"rogue","Schurke: Stealth / Vanish","Rogue: Stealth / Vanish")
        toggle(form,"druid","Druide: Schleichen","Druid: Prowl")
        toggle(form,"targetCombat","Target auch im Kampf","Target in combat")
        toggle(form,"stealthCombat","Stealth auch im Kampf","Stealth in combat")
        note(form,"Ein Gegner muss angreifbar sein. Duellgegner zählen dazu. Neue Gegner erscheinen still in der Liste.",
            "An enemy must be attackable. Duel opponents are included. New enemies appear silently in the list.")
    end)
    page("Einsatzgebiete und Namensplaketten","Areas and nameplates",
        "Namensplaketten erweitern die Erkennung. Ohne sie bleiben Target, Fokus und Mouseover. Dungeons und Raids sind ausgeschlossen.",
        "Nameplates expand detection. Without them, target, focus and mouseover remain. Dungeons and raids are excluded.",function(form,v)
        toggle(form,"world","Offene Welt","Open world")
        toggle(form,"battleground","Schlachtfelder (eingeschränkt)","Battlegrounds (limited)")
        toggle(form,"arena","Arenen (eingeschränkt)","Arenas (limited)")
        form:Note({text=function()
            return NS.Adapter.Nameplates() and tr("Gegnerische Namensplaketten sind eingeschaltet.","Enemy nameplates are enabled.")
                or tr("Namensplaketten sind aus. Gegner können fehlen.","Nameplates are off. Enemies may be missed.")
        end})
        form:Buttons({anchor="nameplateButton",
            {text=tr("Namensplaketten einschalten","Enable nameplates"),visible=function()return not NS.Adapter.Nameplates()end,
                enabled=function()return not NS.Adapter.Combat()end,
                onClick=function()NS.Adapter.EnableNameplates();v:Changed()end}})
    end)
    page("Banner gestalten","Style your banners","Farbe, Schrift und Größe sind anpassbar. Jede Warnung zeigt den Spielernamen und das beobachtete Ereignis.",
        "Customize color, font and size. Each alert shows the player name and observed event.",function(form,v)
        v:Color(form,{key="targetColor",label=tr("Target-Farbe","Target color")})
        v:Color(form,{key="stealthColor",label=tr("Stealth-Farbe","Stealth color")})
        form:Select({key="font",label=tr("Schriftstil","Font style"),options=U.Fonts})
        form:Buttons({{text=tr("Vorschau testen","Test preview"),onClick=function()
            NS.Display.Preview(S.PreviewConfig(v.draft),"target");NS.Display.Preview(S.PreviewConfig(v.draft),"stealth")end}})
        slider(form,"bannerScale","Bannergröße","Banner scale",.6,2,.1)
        slider(form,"duration","Anzeigedauer (s)","Display duration (s)",1,15,1)
    end)
    page("Deine Gegnerliste","Your enemy list","Die Liste ist ein eigener verschiebbarer Bereich und wächst mit der Zahl der Gegner. Gegner außer Sicht bleiben anklickbar und werden nach 30 Sekunden ausgegraut.",
        "The list has its own movable area and grows with the number of enemies. Enemies out of sight stay clickable and turn grey after 30 seconds.",function(form)
        form:Select({key="listMode",label=tr("Sichtbarkeit","Visibility"),options=U.ListModes})
        slider(form,"listRows","Maximale Zeilen","Maximum rows",3,20,1)
        slider(form,"listWidth","Listenbreite","List width",260,600,10)
    end)
    page("Deine Sounds","Your sounds","Wähle je Warnart einen Klang oder schalte ihn aus. Stealth darf Target unterbrechen. Eigene Dateien und Soundkanäle findest du später in den Sounds-Einstellungen.",
        "Choose a sound per alert or disable it. Stealth may interrupt target audio. Custom files and channels are in the full Sound settings.",function(form,v)
        for _,kind in ipairs({"target","stealth"})do
            toggle(form,kind.."Sound",kind=="target" and "Target-Sound" or "Stealth-Sound",kind=="target" and "Target sound" or "Stealth sound")
            form:Select({key=kind.."SoundID",label=tr("Klang","Sound"),parent=kind.."Sound",options=function()return NS.Sounds.Catalog(v.draft)end,
                button={text=tr("Anhören","Listen"),onClick=function()
                    NS.Sounds.Play(S.PreviewConfig(v.draft),kind,NS.Adapter.Clock(),true)
                    if NS.Sounds.error then v:SetMessage(NS.Sounds.error) end
                end}})
        end
        slider(form,"soundPause","Gemeinsame Soundpause (s)","Shared sound pause (s)",0,10,.1)
    end)
    page("Verlauf und eigener Chat","History and local chat","Der Verlauf speichert erkannte Ereignisse unabhängig von Banner und Sound: sieben Tage, maximal 1.000 je Charakter. Chatmeldungen bleiben ausschließlich bei dir.",
        "History records observed events independently of banners and sounds: seven days, up to 1,000 per character. Chat messages are local only.",function(form)
        toggle(form,"historyEnabled","Ereignisverlauf speichern","Save event history")
        toggle(form,"targetChat","Target zusätzlich im eigenen Chat","Target alerts in local chat")
        toggle(form,"stealthChat","Stealth zusätzlich im eigenen Chat","Stealth alerts in local chat")
    end)
    page("Test und Positionen","Test and positions","Teste beide Warnarten und platziere Banner und Gegnerliste hier. Vorschauen erzeugen keine Einträge in Gegnerliste oder Verlauf.",
        "Test both alert types and place the displays. Previews create no entries in the enemy list or history.",function(form,v)
        toggle(form,"separate","Getrennte Positionen für Target und Stealth","Separate target and stealth positions",{onChange=function()NS.Display.EndPlacement()end})
        form:Buttons({anchor="placement",
            {text=tr("Target testen","Test target"),onClick=function()NS.Display.Preview(S.PreviewConfig(v.draft),"target")end},
            {text=tr("Stealth testen","Test stealth"),onClick=function()NS.Display.Preview(S.PreviewConfig(v.draft),"stealth")end},
            {text=tr("Banner und Liste positionieren","Position banners and list"),onClick=function()NS.Display.Placement(v)end}})
        note(form,"Mit /zwatch unlock verschiebst du später die Banner, /zwatch lock sperrt sie wieder. Die Gegnerliste ziehst du an ihrer Kopfleiste; /zwatch list zeigt sie auch ohne Gegner.",
            "Use /zwatch unlock to move the banners later and /zwatch lock to lock them again. Drag the enemy list by its header; /zwatch list shows it without enemies too.")
    end)
    page("ZENIAL Watch ist bereit","ZENIAL Watch is ready","Prüfe deine Auswahl. „Fertig“ speichert die accountweiten Einstellungen. Alle weiteren Regler findest du jederzeit unter /zwatch.",
        "Review your choices. Finish saves account-wide settings. All additional controls are available through /zwatch.",function(form,v)
        form:Note({text=function()return summaryText(v)end})
    end)
    S.wizard=W.New({label="Watch",steps=pages,store=db.setup,
        capture=function()return sanitize(nil,NS.App.db)end,sanitize=sanitize,
        default=function(key)return L.Defaults[key]end,
        apply=function(draft)for _,key in ipairs(keys)do NS.App.db[key]=L.Copy(draft[key])end;NS.App:Changed()end,
        beforeShow=U.HideAll,closeTransient=NS.Display.EndPlacement,
        busy=S.Busy})
end
function S.Open()if S.wizard then return S.wizard:Open(false)end end
function S.Schedule()if S.wizard then S.wizard:Schedule()end end
