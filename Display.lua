local _, NS = ...
local D = {banners = {}, rows = {}, bound = {}, offset = 0, manual = false}
NS.Display = D
local T, A, L, tr = NS.Theme, NS.Adapter, NS.Logic, NS.Text

-- Enemy list metrics in list units (before listScale).
local HEADER, STATUS, ROW, STEP, PAD, FOOTER, EMPTY = 30, 18, 40, 42, 8, 16, 64
local MAX_ROWS = 20
local BANNER_WIDTH = 520
local FONTS = {
    standard = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",
    comic = "Fonts\\SKURRI.TTF",
    epic = "Fonts\\MORPHEUS.TTF",
    heavy = "Fonts\\FRIZQT__.TTF",
}

local function frame(kind, name, parent, template)
    return CreateFrame(kind, name, parent or UIParent, template or (BackdropTemplateMixin and "BackdropTemplate" or nil))
end

-- Targeting by exact full name (realm suffix included when the client reports one)
-- stays valid while nameplate unit tokens are reassigned during combat.
local function targetMacro(name) return "/targetexact " .. name end

local function uiRatio(f) return f:GetEffectiveScale() / UIParent:GetEffectiveScale() end

-- Font strings are refreshed several times a second; only a changed text reaches the client.
local function setText(region, text)
    if region.zenialText ~= text then
        region.zenialText = text
        region:SetText(text)
    end
end

-- Positions are kept in the addon's own settings; the client must not restore its own copy at login.
local function forgetPlacement(f)
    if f.SetUserPlaced then f:SetUserPlaced(false) end
end

local function className(class)
    return class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class)
end

-- Banner anchors: visible and movable only while the banners are unlocked.
local function draggable(f, save)
    f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if NS.App.db.locked then return end
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing(); forgetPlacement(self)
        local x, y = self:GetCenter()
        local px, py = UIParent:GetCenter()
        if L.Finite(x) and L.Finite(y) and L.Finite(px) and L.Finite(py) then
            local ratio = uiRatio(self)
            save(x * ratio - px, y * ratio - py)
            NS.App:Changed()
        end
    end)
end

---------------------------------------------------------------------------------------------------
-- Enemy list: position, moving and resizing
---------------------------------------------------------------------------------------------------

-- The list hangs on its top edge and grows downwards. Rows therefore keep their screen position
-- when the height changes, which the fixed secure click areas need during combat.
function D.SaveListPosition()
    local db, list = NS.App.db, D.list
    local left, top, height = list:GetLeft(), list:GetTop(), UIParent:GetHeight()
    if not (L.Finite(left) and L.Finite(top) and L.Finite(height)) then return false end
    local ratio = uiRatio(list)
    db.listAnchor, db.listX, db.listY = "TOPLEFT", left * ratio, top * ratio - height
    D.geometry = nil
    return true
end

-- Before 0.2.0 a dragged list was saved by its centre and had the fixed height 70 + listRows * 42.
-- Convert that once to the same top-left corner.
function D.MigrateListAnchor(db)
    if db.listAnchor ~= "CENTER" then return end
    -- During loading the UI scale may not be final yet; the next refresh after login converts.
    if type(IsLoggedIn) == "function" and not IsLoggedIn() then return end
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    if not (L.Finite(width) and L.Finite(height)) or width <= 0 or height <= 0 then return end
    local oldWidth = db.listWidth * db.listScale
    local oldHeight = (70 + db.listRows * 42) * db.listScale
    db.listAnchor = "TOPLEFT"
    db.listX = width / 2 + db.listX - oldWidth / 2
    db.listY = db.listY + oldHeight / 2 - height / 2
end

-- In combat with bound click areas the list must neither move nor vanish.
function D.Pinned()
    return A.Combat() and next(D.bound) ~= nil
end

local function listFree()
    return not NS.App.db.listLocked and not D.dragging and not D.sizing and not D.Pinned()
end

function D.BeginDrag()
    if not listFree() then return end
    D.dragging = true
    -- Secure click areas cannot follow the list; they return when the drag ends.
    D.HideClicks()
    D.list:StartMoving()
end

function D.EndDrag(cancel)
    if not D.dragging then return end
    D.dragging = false
    D.list:StopMovingOrSizing(); forgetPlacement(D.list)
    D.geometry = nil
    if cancel then return end
    D.SaveListPosition()
    NS.App:Changed()
end

function D.BeginSize()
    if not listFree() then return false end
    local db = NS.App.db
    -- Fix the top-left corner so the grip stays under the cursor whatever the saved anchor was.
    D.SaveListPosition()
    D.sizing = {width = db.listWidth, rows = db.listRows}
    D.HideClicks()
    D.RefreshList()
end

-- dx/dy: cursor movement since the press in UIParent units, dy growing downwards.
function D.SizeTo(dx, dy)
    local start = D.sizing
    if not start or not L.Finite(dx) or not L.Finite(dy) then return end
    local db = NS.App.db
    local widths, rows = L.Bounds.listWidth, L.Bounds.listRows
    local width = math.floor((start.width + dx / db.listScale) / 10 + .5) * 10
    local count = start.rows + math.floor(dy / (STEP * db.listScale) + .5)
    width = math.max(widths[1], math.min(widths[2], width))
    count = math.max(rows[1], math.min(rows[2], count))
    if width ~= db.listWidth or count ~= db.listRows then
        db.listWidth, db.listRows = width, count
        D.RefreshList()
    end
end

function D.EndSize()
    if not D.sizing then return end
    D.sizing = nil
    NS.App:Changed()
end

---------------------------------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------------------------------

local function rowTooltip(row)
    if not GameTooltip or not row.enemy then return end
    local e = row.enemy
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetText(e.name)
    if not e.visible then
        GameTooltip:AddLine(tr("Zuletzt gesehen: ", "Last seen: ") .. math.floor(A.Clock() - e.lastSeen) .. " s")
        if e.sharedBy and e.sharedBy ~= "?" and e.sharedAt == e.lastSeen then
            GameTooltip:AddLine(tr("Gemeldet von ", "Reported by ") .. e.sharedBy)
        end
    end
    local class = className(e.class)
    if class or e.level then
        GameTooltip:AddLine((class or "") .. (e.level and " · " .. tr("Level ", "Level ") .. e.level or ""))
    end
    if e.guild then
        local r, g, b = T.PaletteColor(e.guildWatched and "guildText" or "textSoft")
        GameTooltip:AddLine("<" .. e.guild .. ">", r, g, b)
    end
    if not e.visible then
        GameTooltip:AddLine(tr("Vergangene Beobachtung; kein aktueller Zielstatus.", "Past observation; no current targeting state."))
    elseif e.target == true then
        GameTooltip:AddLine(NS.Labels.target)
    elseif e.target == nil then
        GameTooltip:AddLine(NS.Labels.unknown)
    end
    if e.stealthAt then
        GameTooltip:AddLine((NS.Labels[e.spell] or NS.Labels.stealth) .. " · " .. math.floor(A.Clock() - e.stealthAt) .. " s")
    end
    if e.note then
        local r, g, b = T.PaletteColor("goldText")
        GameTooltip:AddLine(tr("Notiz: ", "Note: ") .. e.note, r, g, b, true)
    end
    for _, line in ipairs(NS.Rivalry.TooltipLines(e, A.Epoch())) do
        local r, g, b = T.PaletteColor(line.kind == "rival" and "chipOnText" or "muted")
        GameTooltip:AddLine(line.text, r, g, b)
    end
    local r, g, b = T.PaletteColor("muted")
    GameTooltip:AddLine(tr("Rechtsklick: Menü", "Right-click: menu"), r, g, b)
    GameTooltip:Show()
end

local function hideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

local function endDrag() D.EndDrag() end

local function createBanners()
    D.anchors = {}
    for _, kind in ipairs({"shared", "target", "stealth"}) do
        local anchor = frame("Frame", "ZenialWatchAnchor" .. kind)
        D.anchors[kind] = anchor
        anchor:SetSize(BANNER_WIDTH, 38); anchor:SetFrameStrata("HIGH"); T.Panel(anchor, "inset")
        local label = T.Text(anchor, tr("ZENIAL WATCH · ziehen", "ZENIAL WATCH · drag"), "GameFontHighlightSmall", "gold")
        label:SetPoint("CENTER")
        draggable(anchor, function(x, y)
            local db = NS.App.db
            if kind == "shared" then db.x, db.y = x, y else db[kind .. "X"], db[kind .. "Y"] = x, y end
        end)
        anchor:Hide()
    end
    D.bannerFrames = {}
    for i = 1, 3 do
        local f = frame("Frame", nil)
        f:SetSize(BANNER_WIDTH, 60); f:SetFrameStrata("HIGH"); T.Panel(f, "surface")
        f.icon = f:CreateTexture(nil, "ARTWORK"); f.icon:SetSize(30, 30); f.icon:SetPoint("LEFT", 12, 0)
        f.text = T.Text(f, "", "GameFontHighlight")
        f.text:SetPoint("TOPLEFT", 52, -10); f.text:SetWidth(454); f.text:SetWordWrap(true)
        f.meta = T.Text(f, "", "GameFontHighlightSmall", "muted")
        f.meta:SetPoint("TOPLEFT", 52, -36); f.meta:SetWidth(454)
        f:Hide()
        D.bannerFrames[i] = f
    end
    D.summary = frame("Frame", nil)
    D.summary:SetSize(BANNER_WIDTH, 26); D.summary:SetFrameStrata("HIGH"); T.Panel(D.summary, "inset")
    D.summary.text = T.Text(D.summary, "", "GameFontHighlightSmall", "gold")
    D.summary.text:SetPoint("CENTER")
    D.summary:Hide()
end

-- Private-history marks inside a row: an edge bar, a tag and the kill/death balance on the name line.
-- They sit on the row and change nothing of its size, position or click area.
local NO_MARK = "|"
local TAG_HEIGHT, TAG_PAD, MARK_GAP, MARK_RIGHT = 14, 10, 6, 8
local function createMark(row)
    row.markBar = row:CreateTexture(nil, "ARTWORK", nil, 1)
    row.markBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0); row.markBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.markBar:SetWidth(3)
    row.tagBorder = row:CreateTexture(nil, "ARTWORK", nil, 1)
    row.tagBg = row:CreateTexture(nil, "ARTWORK", nil, 2)
    row.tagBg:SetPoint("TOPLEFT", row.tagBorder, "TOPLEFT", 1, -1); row.tagBg:SetPoint("BOTTOMRIGHT", row.tagBorder, "BOTTOMRIGHT", -1, 1)
    row.tagText = T.Text(row, "", "GameFontHighlightSmall")
    row.tagText:SetJustifyV("MIDDLE"); row.tagText:SetPoint("CENTER", row.tagBorder, "CENTER", 0, 0)
    row.balance = T.Text(row, "", "GameFontHighlightSmall")
    row.balance:SetPoint("TOPRIGHT", row, "TOPRIGHT", -MARK_RIGHT, -6)
    T.Tint(row.balance, "SetTextColor", "textSoft")
    for _, part in ipairs({row.markBar, row.tagBorder, row.tagBg, row.tagText, row.balance}) do part:Hide() end
    row.rivalKey = NO_MARK
end

-- Brings the marks of a row up to date; nothing is touched while mark and balance stay as they were.
-- `base`: the width of the name line without any mark.
local function applyMark(row, mark, balance, base)
    local R = NS.Rivalry
    local key = (mark or "") .. "|" .. (balance or "")
    if row.rivalKey == key or not base then return end
    row.rivalKey = key
    local colors = mark and R.Colors[mark]
    row.markBar:SetShown(colors ~= nil); row.tagBorder:SetShown(colors ~= nil)
    row.tagBg:SetShown(colors ~= nil); row.tagText:SetShown(colors ~= nil)
    row.balance:SetShown(balance ~= nil)
    local used, balanceWidth, tagWidth = 0, 0, 0
    if balance then
        setText(row.balance, balance)
        balanceWidth = math.ceil(row.balance:GetStringWidth()); used = balanceWidth
    end
    if colors then
        T.Tint(row.markBar, "SetColorTexture", colors.edge); T.Tint(row.tagBorder, "SetColorTexture", colors.edge)
        T.Tint(row.tagBg, "SetColorTexture", colors.bg); T.Tint(row.tagText, "SetTextColor", colors.text)
        setText(row.tagText, R.Tag(mark))
        tagWidth = math.ceil(row.tagText:GetStringWidth()) + TAG_PAD
        row.tagBorder:ClearAllPoints()
        row.tagBorder:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(MARK_RIGHT + balanceWidth + (balance and MARK_GAP or 0)), -3)
        row.tagBorder:SetSize(tagWidth, TAG_HEIGHT)
        used = used + tagWidth + (balance and MARK_GAP or 0)
    end
    -- The name is cut off before it reaches the tag and the balance.
    row.name:SetWordWrap(used == 0)
    row.name:SetWidth(used == 0 and base or math.max(20, base - used - MARK_GAP))
end

-- Static sample rows for the settings page: the look of a list row, drawn by the same mark code,
-- without click handling. `sample`: name, level, class, status, targeting, mark, balance.
function D.CreateSampleRow(parent)
    local row = frame("Frame", nil, parent)
    T.StyleRow(row); row:SetSize(316, ROW)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(24, 24); row.icon:SetPoint("LEFT", 6, 0)
    row.name = T.Text(row, "", "GameFontHighlight"); row.name:SetPoint("TOPLEFT", 36, -4); row.name:SetWidth(268)
    row.status = T.Text(row, "", "GameFontHighlightSmall", "muted"); row.status:SetPoint("TOPLEFT", 36, -22); row.status:SetWidth(268)
    createMark(row)
    return row
end

function D.SetSampleRow(row, sample, marked)
    setText(row.name, sample.name .. " · " .. sample.level)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[sample.class]
    row.name:SetTextColor(c and c.r or .96, c and c.g or .9, c and c.b or .76)
    setText(row.status, sample.status)
    if sample.targeting then row.status:SetTextColor(unpack(NS.App.db.targetColor)) else T.Tint(row.status, "SetTextColor", "muted") end
    T.SetTexture(row.icon, T.ClassIcon(sample.class))
    applyMark(row, marked and sample.mark or nil, marked and sample.balance or nil, 268)
end

local function createList()
    local list = frame("Frame", "ZenialWatchNearby")
    D.list = list
    -- Below the windows of the game (merchant, bags, character): they cover the list and take the clicks there.
    T.Panel(list, "surface"); list:SetFrameStrata("LOW")
    list:SetClampedToScreen(true); list:SetMovable(true); list:EnableMouse(true); list:RegisterForDrag("LeftButton")
    list:SetScript("OnDragStart", D.BeginDrag)
    list:SetScript("OnDragStop", endDrag)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        D.offset = math.max(0, math.min(math.max(0, #D.rows - NS.App.db.listRows), D.offset - delta))
        D.RefreshList()
    end)

    -- Header band: the visible handle for moving the list.
    D.band = list:CreateTexture(nil, "ARTWORK")
    D.band:SetPoint("TOPLEFT", 5, -5); D.band:SetPoint("TOPRIGHT", -5, -5); D.band:SetHeight(HEADER - 8)
    T.Tint(D.band, "SetColorTexture", "panelRaised", .95)
    D.title = T.Text(list, "ZENIAL WATCH", "GameFontNormalSmall", "gold")
    D.title:SetPoint("TOPLEFT", 12, -10)
    D.count = T.Text(list, "", "GameFontHighlightSmall", "muted")
    D.count:SetPoint("LEFT", D.title, "RIGHT", 8, 0)
    D.handle = CreateFrame("Frame", nil, list)
    D.handle:SetPoint("TOPLEFT", 4, -4); D.handle:SetPoint("TOPRIGHT", -38, -4); D.handle:SetHeight(HEADER - 6)
    D.handle:EnableMouse(true); D.handle:RegisterForDrag("LeftButton")
    D.handle:SetScript("OnDragStart", D.BeginDrag)
    D.handle:SetScript("OnDragStop", endDrag)
    D.handle:SetScript("OnEnter", function(self)
        if not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if NS.App.db.listLocked then
            GameTooltip:SetText(tr("Liste gesperrt · Einstellungen › Gegnerliste", "List locked · Settings › Nearby enemies"))
        elseif D.Pinned() then
            GameTooltip:SetText(tr("Im Kampf fixiert: Klickflächen sind gebunden.", "Fixed in combat: click areas are bound."))
        else
            GameTooltip:SetText(tr("Kopfleiste ziehen: Liste verschieben", "Drag the header: move the list"))
        end
        GameTooltip:Show()
    end)
    D.handle:SetScript("OnLeave", hideTooltip)
    D.settings = T.Button(list, "…", 28, 20, function() NS.SettingsUI.Toggle() end, "secondary")
    D.settings:SetPoint("TOPRIGHT", -7, -6)
    NS.Widgets.Tip(D.settings, "Einstellungen öffnen", "Open settings")

    -- Status line: only present while it says something the rows do not.
    D.status = T.Text(list, "", "GameFontHighlightSmall", "muted")
    D.status:SetPoint("TOPLEFT", 12, -(HEADER + 2)); D.status:SetHeight(STATUS - 4)
    -- Empty state: centred, disabled-grey hint with one concrete next step.
    D.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    D.empty:SetJustifyH("CENTER"); D.empty:SetJustifyV("MIDDLE"); D.empty:SetWordWrap(true); D.empty:Hide()
    D.more = T.Text(list, "", "GameFontHighlightSmall", "muted")
    D.more:SetPoint("BOTTOMLEFT", 12, 7); D.more:Hide()

    D.listFrames = {}
    for i = 1, MAX_ROWS do
        local row = frame("Button", nil, list)
        T.StyleRow(row); row:SetSize(316, ROW)
        row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(24, 24); row.icon:SetPoint("LEFT", 6, 0)
        row.name = T.Text(row, "", "GameFontHighlight"); row.name:SetPoint("TOPLEFT", 36, -4)
        row.status = T.Text(row, "", "GameFontHighlightSmall", "muted"); row.status:SetPoint("TOPLEFT", 36, -22)
        row.status:SetWordWrap(false)
        createMark(row)
        row:RegisterForClicks("RightButtonUp")
        row:SetScript("OnClick", function() if row.enemy then NS.Rivalry.RightClick(row.enemy) end end)
        row:SetScript("OnEnter", function() rowTooltip(row) end)
        row:SetScript("OnLeave", hideTooltip)
        D.listFrames[i] = row
        row:Hide()
    end

    D.grip = NS.Widgets.SizeGrip(list, D.BeginSize, D.SizeTo, D.EndSize)
    D.grip:HookScript("OnEnter", function(self)
        if not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tr("Ziehen: Breite und maximale Zeilenzahl", "Drag: width and maximum rows"))
        GameTooltip:Show()
    end)
    D.grip:HookScript("OnLeave", hideTooltip)
end

function D.Initialize()
    createBanners()
    createList()
    -- No protected children or protected anchors on the moving/sorting ordinary list.
    -- A separate secure parent owns fixed, preallocated click overlays at UIParent coordinates.
    D.secureAvailable = type(RegisterStateDriver) == "function"
    D.CreateClicks()
    D.list:Hide()
    D.list:HookScript("OnHide", function()
        D.EndDrag(true)
        D.sizing = nil
        D.HideClicks()
    end)
end

function D.CreateClicks()
    if D.secureAvailable and not D.clickRoot and not A.Combat() then
        D.clickRoot = CreateFrame("Frame", "ZenialWatchClicks", UIParent, "SecureHandlerStateTemplate")
        -- Bindings stay valid in combat: they target by name and the list keeps
        -- every bound row on its player until combat ends (see D.Slots).
        -- Same layer as the list and only just above its rows, so a window in front of the list also covers these.
        D.clickRoot:SetFrameStrata("LOW"); D.clickRoot:SetFrameLevel(D.list:GetFrameLevel() + 20)
        D.clicks = {}
        for i = 1, MAX_ROWS do
            local b = CreateFrame("Button", nil, D.clickRoot, "SecureActionButtonTemplate")
            b:SetAttribute("type1", "macro")
            -- The client decides by its key-down setting which press fires a secure action,
            -- so an up-only button can silently do nothing.
            b:RegisterForClicks("AnyUp", "AnyDown")
            b:SetScript("PostClick", function(self, button, down)
                if button == "RightButton" and not down and self.enemy then NS.Rivalry.RightClick(self.enemy) end
            end)
            b:SetScript("OnEnter", D.listFrames[i]:GetScript("OnEnter"))
            b:SetScript("OnLeave", D.listFrames[i]:GetScript("OnLeave"))
            -- No dragging through these buttons: a press that moves a little must still target.
            D.clickRoot:SetFrameRef("row" .. i, b)
            D.clicks[i] = b
            b:Hide()
        end
        D.clickRoot:Hide()
    end
    if D.secureAvailable and not D.bannerRoot and not A.Combat() then
        -- Banners change freely in combat, so their click areas are hidden securely there.
        D.bannerRoot = CreateFrame("Frame", "ZenialWatchBannerClicks", UIParent, "SecureHandlerStateTemplate")
        D.bannerRoot:SetFrameStrata("HIGH")
        D.bannerClicks = {}
        for i = 1, #D.bannerFrames do
            local b = CreateFrame("Button", nil, D.bannerRoot, "SecureActionButtonTemplate")
            b:SetAttribute("type1", "macro"); b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
            D.bannerClicks[i] = b
            b:Hide()
        end
        RegisterStateDriver(D.bannerRoot, "visibility", "[combat] hide; show")
    end
end

---------------------------------------------------------------------------------------------------
-- Enemy list: secure click areas
---------------------------------------------------------------------------------------------------

function D.HideClicks()
    if D.clickRoot and not A.Combat() then
        D.clickRoot:Hide()
        for _, b in ipairs(D.clicks) do
            b:SetAttribute("macrotext1", nil); b.enemy = nil; b.left = nil; b:Hide()
        end
        D.bound = {}
    end
end

-- Places a secure button over a frame at UIParent coordinates; untouched while nothing changed,
-- because hiding it between mouse down and up would lose the click.
local function cover(b, f, ratio, macro)
    local x, y, width, height = f:GetLeft() * ratio, f:GetTop() * ratio, f:GetWidth() * ratio, f:GetHeight() * ratio
    if b.left ~= x or b.top ~= y or b.width ~= width or b.height ~= height then
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y); b:SetSize(width, height)
        b.left, b.top, b.width, b.height = x, y, width, height
    end
    if b:GetAttribute("macrotext1") ~= macro then b:SetAttribute("macrotext1", macro) end
    if not b:IsShown() then b:Show() end
end

local function uncover(b)
    if b:GetAttribute("macrotext1") ~= nil then b:SetAttribute("macrotext1", nil) end
    if b:IsShown() then b:Hide() end
end

function D.BindClicks()
    D.CreateClicks()
    if not D.clickRoot or A.Combat() then return end
    if D.dragging or D.sizing or not D.list:IsShown() then D.HideClicks(); return end
    local ratio = uiRatio(D.list)
    D.bound = {}
    for i, row in ipairs(D.listFrames) do
        local e, b = row.enemy, D.clicks[i]
        -- Every listed enemy is bound, in sight or not: the macro targets by name and simply finds
        -- nobody when the player has left.
        if row:IsShown() and e and e.name and L.Finite(row:GetLeft()) and L.Finite(row:GetTop()) then
            cover(b, row, ratio, targetMacro(e.name))
            b.enemy = e
            D.bound[i] = {key = e.key, enemy = e}
        else
            uncover(b)
            b.enemy = nil
        end
    end
    if not D.clickRoot:IsShown() then D.clickRoot:Show() end
    D.boundHeight = D.height
end

-- Which enemy each row shows, and how many rows that takes. Out of combat: the sorted rows from the
-- scroll offset. In combat: bound rows keep their player in place, because their secure click areas
-- cannot change; other enemies fill the free rows and are marked as not clickable.
function D.Slots(rows, limit)
    local slots, clickable = {}, {}
    if not D.Pinned() then
        local count = math.max(0, math.min(limit, #rows - D.offset))
        for i = 1, count do slots[i] = rows[i + D.offset]; clickable[i] = true end
        return slots, clickable, count
    end
    local used, count = {}, 0
    for i = 1, MAX_ROWS do
        local bound = D.bound[i]
        if bound then
            local e = bound.enemy
            for _, r in ipairs(rows) do if r.key == bound.key then e = r; break end end
            slots[i] = e; clickable[i] = true; used[bound.key] = true; count = i
        end
    end
    local j = 1
    for i = 1, math.max(limit, count) do
        if not slots[i] then
            while rows[j] and used[rows[j].key] do j = j + 1 end
            if not rows[j] then break end
            slots[i] = rows[j]; j = j + 1
            if i > count then count = i end
        end
    end
    return slots, clickable, count
end

---------------------------------------------------------------------------------------------------
-- Enemy list: refresh
---------------------------------------------------------------------------------------------------

-- Hint for the empty nearby list; "" while rows exist.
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

-- What the rows cannot say themselves: why Watch is idle, missing nameplates, limited detection in PvP.
local function statusNote(app, nameplates)
    -- Not active here: the concrete reason (disabled, dungeon, area switched off).
    if not app.active then return app.status end
    local note = not nameplates and tr("Namensplaketten aus", "Nameplates off") or ""
    if app.limited then note = (note ~= "" and note .. " · " or "") .. app.status end
    return note
end

local function rowStatus(e, now)
    if not e.visible then
        -- Hidden from view and never seen again since: that is what the row is about.
        if e.stealthAt and e.stealthAt >= e.lastSeen and L.Present(e, now) and NS.Labels[e.spell] then
            return NS.Labels[e.spell] .. " · " .. math.floor(now - e.stealthAt) .. " s"
        end
        local label = not L.Present(e, now) and NS.Labels.lastSeen
            or e.sharedAt == e.lastSeen and NS.Labels.shared or NS.Labels.outOfSight
        return label .. " · " .. math.floor(now - e.lastSeen) .. " s"
    end
    if e.target == true then return NS.Labels.target end
    if e.stealthAt and now - e.stealthAt <= 10 then return tr("Stealth beobachtet", "Stealth observed") end
    return e.target == nil and NS.Labels.unknown or NS.Labels.notTarget
end

-- Scale, width and position change only with the settings. They are applied when they differ from
-- what the frame already has, and never while the user drags or bound click areas pin the list.
local function applyGeometry(db)
    local g = D.geometry
    if g and g.scale == db.listScale and g.width == db.listWidth and g.anchor == db.listAnchor
        and g.x == db.listX and g.y == db.listY then return end
    D.geometry = {scale = db.listScale, width = db.listWidth, anchor = db.listAnchor, x = db.listX, y = db.listY}
    D.list:SetScale(db.listScale); D.list:SetWidth(db.listWidth)
    D.list:ClearAllPoints()
    D.list:SetPoint(db.listAnchor, UIParent, db.listAnchor, db.listX / db.listScale, db.listY / db.listScale)
end

local function applyRows(top, width)
    if D.rowTop == top and D.rowWidth == width then return end
    D.rowTop, D.rowWidth = top, width
    for i, row in ipairs(D.listFrames) do
        row:ClearAllPoints(); row:SetPoint("TOPLEFT", 12, -top - (i - 1) * STEP); row:SetWidth(width - 24)
        row.name:SetWidth(width - 72); row.status:SetWidth(width - 72)
        if row.rivalKey ~= NO_MARK then row.rivalKey = nil end
    end
    D.status:SetWidth(width - 24)
    D.empty:ClearAllPoints(); D.empty:SetPoint("TOPLEFT", 16, -top - 2); D.empty:SetSize(width - 32, EMPTY - 4)
    D.more:SetWidth(width - 44)
end

function D.RefreshList()
    if not D.list then return end
    local app, db = NS.App, NS.App.db
    local now, combat = A.Clock(), A.Combat()
    D.rows = app.active and L.Rows(app.enemies, now, db.listHold) or {}
    local total, limit = #D.rows, math.min(db.listRows, MAX_ROWS)
    D.offset = math.max(0, math.min(D.offset, math.max(0, total - limit)))
    local pinned = D.Pinned()
    -- The client keeps the list on screen. A pinned list that outgrew the space below it would be
    -- pushed up, away from its click areas, so in combat it takes only the rows that fit.
    local room
    if pinned and D.rowTop then
        local top = D.list:GetTop()
        if L.Finite(top) and top > 0 then
            room = math.max(D.boundHeight or 0, math.floor(top))
            limit = math.min(limit, math.max(0, math.floor((room - D.rowTop - PAD - FOOTER) / STEP)))
        end
    end
    local slots, clickable, count = D.Slots(D.rows, limit)

    local nameplates = A.Nameplates()
    local note = statusNote(app, nameplates)
    if not pinned then
        if db.listAnchor == "CENTER" then D.MigrateListAnchor(db) end
        if not D.dragging then applyGeometry(db) end
    end
    -- Pinned rows stay where their click areas are, so the row layout waits for the end of combat.
    if not pinned or not D.rowTop then applyRows(HEADER + (note ~= "" and STATUS or 0), db.listWidth) end
    setText(D.status, note)
    D.status:SetShown(note ~= "" and D.rowTop > HEADER)

    local shown = {}
    for i, row in ipairs(D.listFrames) do
        local e = slots[i]
        row.enemy = e
        row.unclickable = e ~= nil and combat and not (pinned and clickable[i])
        row:SetShown(e ~= nil)
        if e then
            shown[e] = true
            setText(row.name, e.name .. (e.level and " · " .. e.level or ""))
            local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class or ""]
            row.name:SetTextColor(c and c.r or .96, c and c.g or .9, c and c.b or .76)
            local status = rowStatus(e, now)
            if row.unclickable then status = status .. tr(" · im Kampf nicht anklickbar", " · not clickable in combat")
            elseif db.listGuild and e.guild then status = status .. " · <" .. e.guild .. ">" end
            setText(row.status, status)
            local present = L.Present(e, now)
            row:SetAlpha(row.unclickable and .35 or present and 1 or .5)
            if e.visible and e.target == true then
                row.status:SetTextColor(unpack(db.targetColor))
            else
                T.Tint(row.status, "SetTextColor", "muted")
            end
            T.SetTexture(row.icon, T.ClassIcon(e.class))
            row.icon:SetAlpha(present and 1 or .5)
            applyMark(row, NS.Rivalry.Mark(e) or e.guildWatched and "guild" or nil, NS.Rivalry.Balance(e), D.rowWidth and D.rowWidth - 72)
        end
    end

    local empty = total == 0 and count == 0
    setText(D.empty, D.EmptyText(empty))
    D.empty:SetShown(empty)
    setText(D.count, total > 0 and tostring(total) or "")
    local hidden = 0
    for _, e in ipairs(D.rows) do
        if not shown[e] then hidden = hidden + 1 end
    end
    D.more:SetShown(hidden > 0)
    if hidden > 0 then
        -- Pinned rows do not scroll, so the hint leaves the mouse wheel out.
        setText(D.more, "+ " .. hidden .. (pinned and tr(" weitere", " more")
            or tr(" weitere · Mausrad scrollt", " more · mouse wheel scrolls")))
    end

    -- While the grip is dragged the list shows its full size, so the maximum is visible.
    local body = D.sizing and limit or count
    local height = D.rowTop + (body > 0 and body * STEP or EMPTY) + PAD + (hidden > 0 and FOOTER or 0)
    if pinned then
        -- Never below the height the click areas were bound at (the list may have stood at the
        -- screen edge then), never beyond the room measured above.
        height = math.max(height, D.boundHeight or height)
        if room then height = math.min(height, room) end
    end
    if D.height ~= height then D.height = height; D.list:SetHeight(height) end

    local show = db.enabled and ((db.listMode == "auto" and total > 0) or db.listMode == "always" or D.manual)
    D.list:SetShown(show or pinned or D.sizing ~= nil)
    D.grip:SetShown(not db.listLocked and not pinned)
    D.BindClicks()
end

---------------------------------------------------------------------------------------------------
-- Banners
---------------------------------------------------------------------------------------------------

function D.Show(event, db)
    if event.preview then event.config = L.Copy(db) end
    D.banners = L.Banners(D.banners, event, A.Clock(), db.duration)
    D.UpdateBanners(db)
end

-- Rival and guild banners stack with the target banners and use their position.
local function bannerKind(kind) return (kind == "rival" or kind == "guild") and "target" or kind end
-- Banners whose click targets the player.
local CLICKABLE = {target = true, guild = true}
local AFTER_COMBAT = tr(" · Klick zum Anvisieren nach dem Kampf", " · click to target after combat")

local function bannerPosition(db, kind)
    kind = bannerKind(kind)
    if db.separate then return db[kind .. "X"], db[kind .. "Y"] end
    return db.x, db.y
end

function D.UpdateBanners(override)
    if not D.bannerFrames then return end
    -- Nothing queued and everything already hidden: the common case between alerts.
    if #D.banners == 0 and D.bannersIdle then return end
    local liveDB, now, combat = override or NS.App.db, A.Clock(), A.Combat()
    local live = {}
    for _, e in ipairs(D.banners) do if e.expires > now then live[#live + 1] = e end end
    D.banners = live
    local counts = {shared = 0, target = 0, stealth = 0}
    for i, f in ipairs(D.bannerFrames) do
        local e = live[i]
        f:SetShown(e ~= nil)
        if e then
            local db = e.config or liveDB
            local group = db.separate and bannerKind(e.kind) or "shared"
            local offset = counts[group]
            local height = math.max(70, db.fontSize * 2 + 44)
            counts[group] = offset + (height + 6) * db.bannerScale
            local hint = CLICKABLE[e.kind] and not e.preview and D.bannerRoot ~= nil and combat
            -- Layout only when this frame shows something else than at the last tick.
            if f.entry ~= e or f.db ~= db or f.offset ~= offset or f.hint ~= hint then
                f.entry, f.db, f.offset, f.hint = e, db, offset, hint
                local x, y = bannerPosition(db, e.kind)
                f:SetFrameStrata(e.preview and "FULLSCREEN_DIALOG" or "HIGH")
                f:SetHeight(height); f:SetScale(db.bannerScale)
                f:ClearAllPoints(); f:SetPoint("CENTER", UIParent, "CENTER", x / db.bannerScale, (y - offset) / db.bannerScale)
                f.text:SetText((e.preview and NS.Labels.preview .. " · " or "") .. e.name)
                f.text:SetHeight(db.fontSize * 2 + 8)
                if e.kind == "rival" then T.Tint(f.text, "SetTextColor", NS.Rivalry.BannerColors[e.mark])
                elseif e.kind == "guild" then T.Tint(f.text, "SetTextColor", "guildText")
                else f.text:SetTextColor(unpack(db[e.kind .. "Color"])) end
                f.text:SetFont(FONTS[db.font], db.fontSize, db.font == "heavy" and "THICKOUTLINE" or "OUTLINE")
                f.meta:ClearAllPoints(); f.meta:SetPoint("TOPLEFT", 52, -(db.fontSize * 2 + 24))
                local class = className(e.class)
                local rival = NS.Rivalry
                f.meta:SetText(e.kind == "rival" and rival.BannerMeta(e, A.Epoch())
                    or e.kind == "guild" and NS.Players.GuildMeta(e) .. (hint and AFTER_COMBAT or "")
                    or (NS.Labels[e.spell or e.kind] or NS.Labels.stealth) .. (class and " · " .. class or "")
                    .. (e.mark and " · " .. rival.Name(e.mark) .. (e.balance and " " .. e.balance or "") or "")
                    .. (hint and AFTER_COMBAT or ""))
                f.icon:SetTexture(e.kind == "rival" and NS.Rivalry.Icons[e.mark]
                    or e.kind == "guild" and "Interface\\Icons\\INV_Misc_TabardPVP_01"
                    or e.kind == "target" and "Interface\\Icons\\Ability_Hunter_SniperShot" or "Interface\\Icons\\Ability_Stealth")
            end
        else
            f.entry = nil
        end
    end
    D.BindBanners(live)
    D.summary:SetShown(#live > 3)
    if #live > 3 then
        -- Below the stack that holds the last visible banner, at that stack's position and scale.
        local last = live[3]
        local db = last.config or liveDB
        local x, y = bannerPosition(db, last.kind)
        local offset = counts[db.separate and bannerKind(last.kind) or "shared"]
        D.summary:SetScale(db.bannerScale)
        D.summary:ClearAllPoints()
        D.summary:SetPoint("CENTER", UIParent, "CENTER", x / db.bannerScale, (y - offset) / db.bannerScale)
        D.summary.text:SetText("+ " .. (#live - 3) .. tr(" weitere Ereignisse", " more events"))
    end
    -- Click areas cannot be released in combat, so a pass after combat still has to run.
    D.bannersIdle = #live == 0 and not combat
end

-- Left-click on a target or guild alert targets that player. Bound only out of combat and while
-- locked (unlocked, the anchors are dragged instead); in combat the secure driver hides them.
function D.BindBanners(live)
    D.CreateClicks()
    if not D.bannerRoot or A.Combat() then return end
    local scale = UIParent:GetEffectiveScale()
    for i, b in ipairs(D.bannerClicks) do
        local f, e = D.bannerFrames[i], live[i]
        if NS.App.db.locked and e and CLICKABLE[e.kind] and not e.preview and e.name and f:IsShown()
            and L.Finite(f:GetLeft()) and L.Finite(f:GetTop()) then
            cover(b, f, f:GetEffectiveScale() / scale, targetMacro(e.name))
        else
            uncover(b)
        end
    end
end

function D.RefreshAnchors()
    local db = NS.App.db
    for kind, f in pairs(D.anchors or {}) do
        local shared = kind == "shared"
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", shared and db.x or db[kind .. "X"], shared and db.y or db[kind .. "Y"])
        f:SetShown(not db.locked and db.separate ~= shared)
    end
end

-- Full refresh after a settings change or a client event (not the periodic tick): the list geometry
-- is applied again even if the settings did not change, in case anything else moved the frame.
function D.Refresh()
    D.geometry = nil
    D.RefreshAnchors(); D.RefreshList(); D.UpdateBanners()
end

function D.Preview(db, kind, mark)
    local _, class = A.Call(UnitClass, "player")
    if kind == "guild" then
        D.Show({kind = "guild", class = L.Clean(class, 20), preview = true, name = A.FullName("player") or tr("Testgegner", "Test enemy"),
            guild = tr("Testgilde", "Test guild")}, db or NS.App.db)
        NS.Sounds.Play(db or NS.App.db, "guild", A.Clock(), true)
        return
    elseif kind == "rival" then
        D.Show({kind = "rival", mark = mark or "nemesis", class = L.Clean(class, 20), preview = true,
            name = A.FullName("player") or tr("Testgegner", "Test enemy"),
            standing = {key = "preview", kills = 2, deaths = 7, assists = 0, last = A.Epoch() - 2 * 86400},
            bounty = {kills = 7, members = 5, last = A.Epoch() - 7200}}, db or NS.App.db)
        NS.Sounds.Play(db or NS.App.db, "rival", A.Clock(), true)
        return
    end
    D.Show({kind = kind or "target", spell = kind == "stealth" and "stealth" or nil,
        name = A.FullName("player") or tr("Testgegner", "Test enemy"), class = L.Clean(class, 20), preview = true}, db or NS.App.db)
    NS.Sounds.Play(db or NS.App.db, kind or "target", A.Clock(), true)
end

---------------------------------------------------------------------------------------------------
-- Placement from the wizard and the settings
---------------------------------------------------------------------------------------------------

function D.EndPlacement()
    for _, f in ipairs(D.ghosts or {}) do f:Hide() end
    D.ghosts = {}; D.placing = nil
end

function D.Placement(view)
    if A.Combat() then return end
    D.EndPlacement(); D.placing = view
    local db = view.draft
    D.MigrateListAnchor(db)
    local captions = {shared = tr("Warnbanner", "Alert banners"), target = tr("Target-Warnung", "Target alert"),
        stealth = tr("Stealth-Warnung", "Stealth alert"), list = tr("Gegnerliste", "Enemy list")}
    D.ghosts = {}
    for _, kind in ipairs(db.separate and {"target", "stealth", "list"} or {"shared", "list"}) do
        local isList = kind == "list"
        local f = frame("Frame", nil)
        f:SetSize(isList and db.listWidth * db.listScale or BANNER_WIDTH, 90)
        f:SetFrameStrata("FULLSCREEN_DIALOG"); T.Panel(f, "surface"); f:SetClampedToScreen(true)
        local anchor = isList and db.listAnchor or "CENTER"
        local x = isList and db.listX or kind == "shared" and db.x or db[kind .. "X"]
        local y = isList and db.listY or kind == "shared" and db.y or db[kind .. "Y"]
        f:SetPoint(anchor, UIParent, anchor, x, y)
        local label = T.Text(f, captions[kind] .. tr(" · zum Verschieben ziehen", " · drag to move"), "GameFontNormal", "gold")
        label:SetPoint("TOPLEFT", 12, -12); label:SetWidth(f:GetWidth() - 24); label:SetHeight(36); label:SetWordWrap(true)
        f.label = label
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton"); f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local draft = view.draft
            if isList then
                -- The list is saved by its top-left corner (see D.SaveListPosition).
                local left, top, height = self:GetLeft(), self:GetTop(), UIParent:GetHeight()
                if not (L.Finite(left) and L.Finite(top) and L.Finite(height)) then return end
                draft.listAnchor, draft.listX, draft.listY = "TOPLEFT", left, top - height
            else
                local cx, cy = self:GetCenter()
                local px, py = UIParent:GetCenter()
                if not (L.Finite(cx) and L.Finite(cy) and L.Finite(px) and L.Finite(py)) then return end
                if kind == "shared" then draft.x, draft.y = cx - px, cy - py
                else draft[kind .. "X"], draft[kind .. "Y"] = cx - px, cy - py end
            end
            view:Changed()
        end)
        local close = T.Button(f, tr("Positionierung beenden", "Finish positioning"), 176, 24, function() D.EndPlacement() end)
        close:SetPoint("BOTTOMRIGHT", -8, 6)
        D.ghosts[#D.ghosts + 1] = f
    end
end
