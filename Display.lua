local _,NS=...
local D={banners={},rows={},offset=0,manual=false}; NS.Display=D
local T,A,L,tr=NS.Theme,NS.Adapter,NS.Logic,NS.Text
local function frame(kind,name,parent,template)
    return CreateFrame(kind,name,parent or UIParent,template or (BackdropTemplateMixin and "BackdropTemplate" or nil))
end
-- Targeting by exact full name (realm suffix included when the client reports one)
-- stays valid while nameplate unit tokens are reassigned during combat.
local function targetMacro(name) return "/targetexact "..name end
local function draggable(f,save,alwaysMovable)
    f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function(self)
        if NS.App.db.locked and not alwaysMovable then return end
        -- Secure click areas cannot follow a moved list during combat.
        if alwaysMovable and D.Pinned() then return end
        if alwaysMovable then D.dragging=true end
        D.HideClicks(); self:StartMoving()
    end)
    f:SetScript("OnDragStop",function(self)
        self:StopMovingOrSizing()
        if alwaysMovable then D.dragging=false end
        local x,y=self:GetCenter(); local px,py=UIParent:GetCenter()
        if L.Finite(x) and L.Finite(y) and L.Finite(px) and L.Finite(py) then
            local ratio=self:GetEffectiveScale()/UIParent:GetEffectiveScale()
            save(x*ratio-px,y*ratio-py); NS.App:Changed()
        end
    end)
end
function D.Initialize()
    D.anchors={}
    for _,kind in ipairs({"shared","target","stealth"}) do
        local anchor=frame("Frame","ZenialWatchAnchor"..kind); D.anchors[kind]=anchor
        anchor:SetSize(520,38); anchor:SetFrameStrata("HIGH"); T.Panel(anchor,"inset")
        local label=T.Text(anchor,tr("ZENIAL WATCH · ziehen","ZENIAL WATCH · drag"),"GameFontHighlightSmall","gold"); label:SetPoint("CENTER")
        draggable(anchor,function(x,y)
            local db=NS.App.db
            if kind=="shared" then db.x,db.y=x,y else db[kind.."X"],db[kind.."Y"]=x,y end
        end)
        anchor:Hide()
    end
    D.bannerFrames={}
    for i=1,3 do
        local f=frame("Frame",nil); f:SetSize(520,60); f:SetFrameStrata("HIGH"); T.Panel(f,"surface")
        f.icon=f:CreateTexture(nil,"ARTWORK"); f.icon:SetSize(30,30); f.icon:SetPoint("LEFT",12,0)
        f.text=T.Text(f,"","GameFontHighlight"); f.text:SetPoint("TOPLEFT",52,-10); f.text:SetWidth(454); f.text:SetWordWrap(true)
        f.meta=T.Text(f,"","GameFontHighlightSmall","muted"); f.meta:SetPoint("TOPLEFT",52,-36); f.meta:SetWidth(454)
        f:Hide(); D.bannerFrames[i]=f
    end
    D.summary=frame("Frame",nil); D.summary:SetSize(520,26); D.summary:SetFrameStrata("HIGH"); T.Panel(D.summary,"inset")
    D.summary.text=T.Text(D.summary,"","GameFontHighlightSmall","gold"); D.summary.text:SetPoint("CENTER"); D.summary:Hide()
    D.list=frame("Frame","ZenialWatchNearby"); T.Panel(D.list,"surface"); D.list:SetFrameStrata("MEDIUM")
    D.title=T.Text(D.list,"ZENIAL WATCH","GameFontNormal","gold"); D.title:SetPoint("TOPLEFT",12,-12)
    D.status=T.Text(D.list,"","GameFontHighlightSmall","muted"); D.status:SetPoint("TOPLEFT",12,-34)
    D.status:SetHeight(30)
    -- Empty state: centred, disabled-grey hint with one concrete next step.
    D.empty=D.list:CreateFontString(nil,"OVERLAY","GameFontDisable")
    D.empty:SetPoint("TOPLEFT",16,-76); D.empty:SetJustifyH("CENTER"); D.empty:SetJustifyV("MIDDLE"); D.empty:SetWordWrap(true); D.empty:Hide()
    draggable(D.list,function(x,y) local db=NS.App.db; db.listAnchor="CENTER"; db.listX,db.listY=x,y end,true)
    D.list:EnableMouseWheel(true); D.list:SetScript("OnMouseWheel",function(_,delta)
        D.offset=math.max(0,math.min(math.max(0,#D.rows-NS.App.db.listRows),D.offset-delta)); D.RefreshList()
    end)
    D.settings=T.Button(D.list,"…",28,24,function()NS.SettingsUI.Toggle()end,"secondary"); D.settings:SetPoint("TOPRIGHT",-8,-6)
    NS.Widgets.Tip(D.settings,"Einstellungen öffnen","Open settings")
    D.listFrames={}
    for i=1,20 do
        local row=frame("Button",nil,D.list); T.StyleRow(row); row:SetSize(316,40)
        row.icon=row:CreateTexture(nil,"ARTWORK"); row.icon:SetSize(24,24); row.icon:SetPoint("LEFT",6,0)
        row.name=T.Text(row,"","GameFontHighlight"); row.name:SetPoint("TOPLEFT",36,-4)
        row.status=T.Text(row,"","GameFontHighlightSmall","muted"); row.status:SetPoint("TOPLEFT",36,-22)
        row:RegisterForClicks("RightButtonUp")
        row:SetScript("OnClick",function()if row.enemy then NS.SettingsUI.Details(row.enemy.name) end end)
        row:SetScript("OnEnter",function()
            if not GameTooltip or not row.enemy then return end
            local e=row.enemy; GameTooltip:SetOwner(row,"ANCHOR_LEFT"); GameTooltip:SetText(e.name)
            if not e.visible then GameTooltip:AddLine(tr("Zuletzt gesehen: ","Last seen: ")..math.floor(A.Clock()-e.lastSeen).." s") end
            local class=e.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.class] or e.class)
            if class or e.level then GameTooltip:AddLine((class or "")..(e.level and " · "..tr("Level ","Level ")..e.level or "")) end
            if not e.visible then GameTooltip:AddLine(tr("Vergangene Beobachtung; kein aktueller Zielstatus.","Past observation; no current targeting state."))
            elseif e.target==true then GameTooltip:AddLine(NS.Labels.target)
            elseif e.target==nil then GameTooltip:AddLine(NS.Labels.unknown) end
            if e.stealthAt then GameTooltip:AddLine((NS.Labels[e.spell] or NS.Labels.stealth).." · "..math.floor(A.Clock()-e.stealthAt).." s") end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave",function()if GameTooltip then GameTooltip:Hide() end end)
        D.listFrames[i]=row; row:Hide()
    end
    -- No protected children or protected anchors on the moving/sorting ordinary list.
    -- A separate secure parent owns fixed, preallocated click overlays at UIParent coordinates.
    D.secureAvailable=type(RegisterStateDriver)=="function"
    D.CreateClicks()
    D.list:Hide()
    D.list:HookScript("OnHide",function(self)
        if D.dragging then D.dragging=false; self:StopMovingOrSizing() end
        D.HideClicks()
    end)
end
function D.CreateClicks()
    if D.secureAvailable and not D.clickRoot and not A.Combat() then
        D.clickRoot=CreateFrame("Frame","ZenialWatchClicks",UIParent,"SecureHandlerStateTemplate")
        -- Bindings stay valid in combat: they target by name and the list keeps
        -- every bound row on its player until combat ends (see D.Slots).
        D.clickRoot:SetFrameStrata("HIGH")
        D.clicks={}
        for i=1,20 do
            local b=CreateFrame("Button",nil,D.clickRoot,"SecureActionButtonTemplate")
            b:SetAttribute("type1","macro")
            -- The client decides by its key-down setting which press fires a secure action,
            -- so an up-only button can silently do nothing.
            b:RegisterForClicks("AnyUp","AnyDown")
            b:SetScript("PostClick",function(self,button,down)
                if button=="RightButton" and not down and self.enemy then NS.SettingsUI.Details(self.enemy.name) end
            end)
            b:SetScript("OnEnter",D.listFrames[i]:GetScript("OnEnter")); b:SetScript("OnLeave",D.listFrames[i]:GetScript("OnLeave"))
            D.clickRoot:SetFrameRef("row"..i,b); D.clicks[i]=b; b:Hide()
        end
        D.clickRoot:Hide()
    end
    if D.secureAvailable and not D.bannerRoot and not A.Combat() then
        -- Banners change freely in combat, so their click areas are hidden securely there.
        D.bannerRoot=CreateFrame("Frame","ZenialWatchBannerClicks",UIParent,"SecureHandlerStateTemplate")
        D.bannerRoot:SetFrameStrata("HIGH"); D.bannerClicks={}
        for i=1,#D.bannerFrames do
            local b=CreateFrame("Button",nil,D.bannerRoot,"SecureActionButtonTemplate")
            b:SetAttribute("type1","macro"); b:RegisterForClicks("LeftButtonUp","LeftButtonDown")
            D.bannerClicks[i]=b; b:Hide()
        end
        RegisterStateDriver(D.bannerRoot,"visibility","[combat] hide; show")
    end
end
-- In combat with bound click areas the list must neither move nor vanish.
function D.Pinned()
    if not A.Combat() or not D.bound then return false end
    for _ in pairs(D.bound) do return true end
    return false
end
function D.HideClicks()
    if D.clickRoot and not A.Combat() then
        D.clickRoot:Hide(); for _,b in ipairs(D.clicks) do b:SetAttribute("macrotext1",nil); b.enemy=nil; b.left=nil; b:Hide() end
        D.bound={}
    end
end
function D.BindClicks()
    D.CreateClicks()
    if not D.clickRoot or A.Combat() then return end
    local db=NS.App.db
    if D.dragging or not D.list:IsShown() or not db.locked then D.HideClicks(); return end
    -- This runs several times a second. Only real changes touch a button, because
    -- hiding it between mouse down and up would lose the click.
    local scale=D.list:GetEffectiveScale()/UIParent:GetEffectiveScale()
    D.bound={}
    for i,row in ipairs(D.listFrames) do
        local e=row.enemy
        local b=D.clicks[i]
        local left,top=row:GetLeft(),row:GetTop()
        if row:IsShown() and e and e.visible and e.name and L.Finite(left) and L.Finite(top) then
            local x,y,width,height=left*scale,top*scale,row:GetWidth()*scale,row:GetHeight()*scale
            if b.left~=x or b.top~=y or b.width~=width or b.height~=height then
                b:ClearAllPoints(); b:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",x,y); b:SetSize(width,height)
                b.left,b.top,b.width,b.height=x,y,width,height
            end
            local macro=targetMacro(e.name)
            if b:GetAttribute("macrotext1")~=macro then b:SetAttribute("macrotext1",macro) end
            b.enemy=e; D.bound[i]={key=e.key,enemy=e}; if not b:IsShown() then b:Show() end
        else
            if b:GetAttribute("macrotext1")~=nil then b:SetAttribute("macrotext1",nil) end
            b.enemy=nil; if b:IsShown() then b:Hide() end
        end
    end
    if not D.clickRoot:IsShown() then D.clickRoot:Show() end
end
-- Which enemy each visible row shows. Out of combat: the sorted rows from the scroll offset.
-- In combat: bound rows keep their player in place, because their secure click areas
-- cannot change; other enemies fill the free rows and are marked as not clickable.
function D.Slots(rows,count)
    local slots,clickable={},{}
    if not D.Pinned() then
        for i=1,count do slots[i]=rows[i+D.offset]; clickable[i]=true end
        return slots,clickable
    end
    local used={}
    for i=1,count do
        local bound=D.bound[i]
        if bound then
            local e=bound.enemy
            for _,r in ipairs(rows) do if r.key==bound.key then e=r; break end end
            slots[i]=e; clickable[i]=true; used[bound.key]=true
        end
    end
    local j=1
    for i=1,count do
        if not slots[i] then
            while rows[j] and used[rows[j].key] do j=j+1 end
            slots[i]=rows[j]; j=j+1
        end
    end
    return slots,clickable
end
function D.RefreshList()
    if not D.list then return end
    local app,db=NS.App,NS.App.db
    D.rows=app.active and L.Rows(app.enemies,A.Clock(),db.listHold) or {}
    D.offset=math.max(0,math.min(D.offset,math.max(0,#D.rows-db.listRows)))
    if not D.dragging then
        D.list:SetScale(db.listScale); D.list:SetSize(db.listWidth,70+db.listRows*42)
        D.list:ClearAllPoints(); D.list:SetPoint(db.listAnchor,UIParent,db.listAnchor,db.listX/db.listScale,db.listY/db.listScale)
    end
    D.status:SetWidth(db.listWidth-24); D.status:SetText((not A.Nameplates() and tr("Namensplaketten aus · ","Nameplates off · ") or "")..app.status)
    local show=(db.enabled and ((db.listMode=="auto" and #D.rows>0) or db.listMode=="always" or (db.listMode=="manual" and D.manual))) or not db.locked
    local pinned=D.Pinned()
    D.list:SetShown(show or pinned)
    local slots,clickable=D.Slots(D.rows,math.min(db.listRows,#D.listFrames))
    for i,row in ipairs(D.listFrames) do
        local e=slots[i]; row.enemy=e; row.unclickable=e~=nil and A.Combat() and not (pinned and clickable[i])
        row:ClearAllPoints(); row:SetPoint("TOPLEFT",12,-66-(i-1)*42); row:SetWidth(db.listWidth-24)
        row.name:SetWidth(db.listWidth-72); row.status:SetWidth(db.listWidth-72)
        row:SetShown(e~=nil)
        if e then
            row.name:SetText(e.name..(e.level and " · "..e.level or ""))
            local c=RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class or ""]
            row.name:SetTextColor(c and c.r or .96,c and c.g or .9,c and c.b or .76)
            local status=not e.visible and NS.Labels.lastSeen.." · "..math.floor(A.Clock()-e.lastSeen).." s"
                or e.target==true and NS.Labels.target
                or e.stealthAt and A.Clock()-e.stealthAt<=10 and tr("Stealth beobachtet","Stealth observed")
                or (e.target==nil and NS.Labels.unknown or NS.Labels.notTarget)
            if row.unclickable then status=status..tr(" · im Kampf nicht anklickbar"," · not clickable in combat") end
            row.status:SetText(status); row:SetAlpha(row.unclickable and .35 or e.visible and 1 or .5)
            if e.visible and e.target==true then row.status:SetTextColor(unpack(db.targetColor)) else T.Tint(row.status,"SetTextColor","muted") end
            T.SetTexture(row.icon,T.ClassIcon(e.class)); row.icon:SetAlpha(e.visible and 1 or .5)
        end
    end
    D.empty:SetWidth(db.listWidth-32); D.empty:SetHeight(math.max(40,db.listRows*42-20))
    D.empty:SetText(D.EmptyText(#D.rows==0))
    D.empty:SetShown(#D.rows==0 and not slots[1])
    D.BindClicks()
end
-- Hint for the empty nearby list; nil while rows exist.
function D.EmptyText(empty)
    if not empty then return "" end
    if not NS.App.active then
        return tr("Watch ist hier nicht aktiv.\nOrte und Modi unter Einstellungen › Allgemein wählen.",
            "Watch is not active here.\nChoose places and modes under Settings › General.")
    elseif not A.Nameplates() then
        return tr("Keine Gegner erfasst.\nSchalte Namensplaketten für Gegner ein: Einstellungen › Allgemein.",
            "No enemies detected.\nTurn on enemy nameplates: Settings › General.")
    end
    return tr("Keine Gegner in Sichtweite.\nSie erscheinen hier, sobald Gegner mit Namensplakette erfasst werden.",
        "No enemies in sight.\nThey appear here once enemies with nameplates are detected.")
end
function D.Show(event,db)
    if event.preview then event.config=L.Copy(db) end
    D.banners=L.Banners(D.banners,event,A.Clock(),db.duration)
    D.UpdateBanners(db)
end
function D.UpdateBanners(override)
    if not D.bannerFrames then return end
    local liveDB,now=override or NS.App.db,A.Clock(); local live={}
    for _,e in ipairs(D.banners) do if e.expires>now then live[#live+1]=e end end; D.banners=live
    local counts={shared=0,target=0,stealth=0}
    for i,f in ipairs(D.bannerFrames) do
        local e=live[i]; f:SetShown(e~=nil)
        if e then
            local db=e.config or liveDB
            local group=db.separate and e.kind or "shared"; local offset=counts[group]
            local height=math.max(70,db.fontSize*2+44); counts[group]=offset+(height+6)*db.bannerScale
            local x=db.separate and db[e.kind.."X"] or db.x; local y=db.separate and db[e.kind.."Y"] or db.y
            f:SetFrameStrata(e.preview and "FULLSCREEN_DIALOG" or "HIGH")
            f:SetHeight(height); f:SetScale(db.bannerScale); f:ClearAllPoints(); f:SetPoint("CENTER",UIParent,"CENTER",x/db.bannerScale,(y-offset)/db.bannerScale)
            f.text:SetText((e.preview and NS.Labels.preview.." · " or "")..e.name); f.text:SetHeight(db.fontSize*2+8); f.text:SetTextColor(unpack(db[e.kind.."Color"]))
            local fonts={standard=STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",comic="Fonts\\SKURRI.TTF",epic="Fonts\\MORPHEUS.TTF",heavy="Fonts\\FRIZQT__.TTF"}
            f.text:SetFont(fonts[db.font],db.fontSize,db.font=="heavy" and "THICKOUTLINE" or "OUTLINE")
            f.meta:ClearAllPoints();f.meta:SetPoint("TOPLEFT",52,-(db.fontSize*2+24))
            local class=e.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.class] or e.class)
            local hint=e.kind=="target" and not e.preview and D.bannerRoot and A.Combat()
                and tr(" · Klick zum Anvisieren nach dem Kampf"," · click to target after combat") or ""
            f.meta:SetText((NS.Labels[e.spell or e.kind] or NS.Labels.stealth)..(class and " · "..class or "")..hint)
            f.icon:SetTexture(e.kind=="target" and "Interface\\Icons\\Ability_Hunter_SniperShot" or "Interface\\Icons\\Ability_Stealth")
        end
    end
    D.BindBanners(live)
    D.summary:SetShown(#live>3)
    if #live>3 then
        local offset=math.max(counts.shared,counts.target,counts.stealth)
        D.summary:ClearAllPoints(); D.summary:SetPoint("CENTER",UIParent,"CENTER",liveDB.x,liveDB.y-offset)
        D.summary.text:SetText("+ "..(#live-3)..tr(" weitere Ereignisse"," more events"))
    end
end
-- Left-click on a target alert targets that player. Bound only out of combat and while
-- locked (unlocked, the anchors are dragged instead); in combat the secure driver hides them.
function D.BindBanners(live)
    D.CreateClicks()
    if not D.bannerRoot or A.Combat() then return end
    local scale=UIParent:GetEffectiveScale()
    for i,b in ipairs(D.bannerClicks) do
        local f,e=D.bannerFrames[i],live[i]
        local left,top=f:GetLeft(),f:GetTop()
        if NS.App.db.locked and e and e.kind=="target" and not e.preview and e.name and f:IsShown() and L.Finite(left) and L.Finite(top) then
            local ratio=f:GetEffectiveScale()/scale
            local x,y,width,height=left*ratio,top*ratio,f:GetWidth()*ratio,f:GetHeight()*ratio
            if b.left~=x or b.top~=y or b.width~=width or b.height~=height then
                b:ClearAllPoints(); b:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",x,y); b:SetSize(width,height)
                b.left,b.top,b.width,b.height=x,y,width,height
            end
            local macro=targetMacro(e.name)
            if b:GetAttribute("macrotext1")~=macro then b:SetAttribute("macrotext1",macro) end
            if not b:IsShown() then b:Show() end
        else
            if b:GetAttribute("macrotext1")~=nil then b:SetAttribute("macrotext1",nil) end
            if b:IsShown() then b:Hide() end
        end
    end
end
function D.Refresh()
    local db=NS.App.db
    for kind,f in pairs(D.anchors or {}) do
        f:ClearAllPoints(); f:SetPoint("CENTER",UIParent,"CENTER",kind=="shared" and db.x or db[kind.."X"],kind=="shared" and db.y or db[kind.."Y"])
        f:SetShown(not db.locked and ((not db.separate and kind=="shared") or (db.separate and kind~="shared")))
    end
    D.RefreshList(); D.UpdateBanners()
end
function D.Preview(db,kind)
    local _,class=A.Call(UnitClass,"player")
    D.Show({kind=kind or "target",spell=kind=="stealth" and "stealth" or nil,
        name=A.FullName("player") or tr("Testgegner","Test enemy"),class=L.Clean(class,20),preview=true},db or NS.App.db)
    NS.Sounds.Play(db or NS.App.db,kind or "target",A.Clock(),true)
end
function D.EndPlacement()
    for _,f in ipairs(D.ghosts or {}) do f:Hide() end
    D.ghosts={}; D.placing=nil
end
function D.Placement(view)
    if A.Combat() then return end
    D.EndPlacement(); D.placing=view
    local db=view.draft
    local groups=db.separate and {"target","stealth","list"} or {"shared","list"}
    D.ghosts={}
    for _,kind in ipairs(groups) do
        local f=frame("Frame",nil); f:SetSize(kind=="list" and db.listWidth or 520,90)
        f:SetFrameStrata("FULLSCREEN_DIALOG"); T.Panel(f,"surface"); f:SetClampedToScreen(true)
        local anchor=kind=="list" and db.listAnchor or "CENTER"
        local x=kind=="list" and db.listX or kind=="shared" and db.x or db[kind.."X"]
        local y=kind=="list" and db.listY or kind=="shared" and db.y or db[kind.."Y"]
        f:SetPoint(anchor,UIParent,anchor,x,y)
        local captions={shared=tr("Warnbanner","Alert banners"),target=tr("Target-Warnung","Target alert"),stealth=tr("Stealth-Warnung","Stealth alert"),list=tr("Gegnerliste","Enemy list")}
        local label=T.Text(f,captions[kind]..tr(" · zum Verschieben ziehen"," · drag to move"),"GameFontNormal","gold"); label:SetPoint("TOPLEFT",12,-12);label:SetWidth(f:GetWidth()-24);label:SetHeight(36);label:SetWordWrap(true)
        f.label=label
        f:SetMovable(true);f:EnableMouse(true);f:RegisterForDrag("LeftButton");f:SetScript("OnDragStart",f.StartMoving)
        f:SetScript("OnDragStop",function(self)
            self:StopMovingOrSizing();local cx,cy=self:GetCenter();local px,py=UIParent:GetCenter()
            if not L.Finite(cx) or not L.Finite(cy) or not L.Finite(px) or not L.Finite(py) then return end
            local dx,dy=cx-px,cy-py
            if kind=="list" then view.draft.listAnchor="CENTER";view.draft.listX,view.draft.listY=dx,dy
            elseif kind=="shared" then view.draft.x,view.draft.y=dx,dy
            else view.draft[kind.."X"],view.draft[kind.."Y"]=dx,dy end
            view:Changed()
        end)
        local close=T.Button(f,tr("Positionierung beenden","Finish positioning"),176,24,function()D.EndPlacement()end);close:SetPoint("BOTTOMRIGHT",-8,6)
        D.ghosts[#D.ghosts+1]=f
    end
end
