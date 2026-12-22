local _, NS = ...
local T, L, tr = NS.Theme, NS.Logic, NS.Text

-- Right-click menu of the enemy list and the small window for a private note. Own frames without secure parts, so both
-- also open in combat, and the menus of the game stay untouched.
local M = {}
NS.PlayerMenu = M
local WIDTH, NOTE_WIDTH, ROW, PAD = 230, 320, 24, 10

-- Escape closes the frame, a click beside it does too.
local function window(name, width)
    local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetClampedToScreen(true); f:EnableMouse(true)
    T.Panel(f, "surface")
    f.title = T.Text(f, "", "GameFontNormalSmall", "gold")
    f.title:SetPoint("TOPLEFT", PAD, -PAD); f.title:SetWidth(width - 2 * PAD); f.title:SetWordWrap(false)
    f:Hide()
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = name end
    pcall(f.RegisterEvent, f, "GLOBAL_MOUSE_DOWN")
    f:SetScript("OnEvent", function(self)
        if self:IsShown() and not (self.IsMouseOver and self:IsMouseOver()) then self:Hide() end
    end)
    return f
end

local function atCursor(f)
    local x, y
    if type(GetCursorPosition) == "function" then x, y = GetCursorPosition() end
    local scale = UIParent:GetEffectiveScale()
    f:ClearAllPoints()
    if L.Finite(x) and L.Finite(y) and L.Finite(scale) and scale > 0 then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- {text, action} for one enemy; read again every time the menu opens.
function M.Entries(e)
    local P, out = NS.Players, {}
    local function add(text, action) out[#out + 1] = {text = text, action = action} end
    if P.Ignored(e.name) then
        add(tr("Nicht mehr ignorieren", "Stop ignoring"), function() P.SetIgnored(e.name, false, e.class) end)
    else
        add(tr("Ignorieren", "Ignore"), function() P.SetIgnored(e.name, true, e.class) end)
    end
    add(P.Note(e.name) and tr("Notiz ändern", "Edit note") or tr("Notiz schreiben", "Write note"), function() M.OpenNote(e) end)
    if e.guild then
        if P.GuildWatched(e.guild) then
            add(tr("Gilde nicht mehr beobachten", "Stop watching guild"), function() P.SetGuild(e.guild, false) end)
        else
            add(tr("Gilde beobachten", "Watch guild"), function() P.SetGuild(e.guild, true) end)
        end
    end
    if NS.Rivalry.CanOpen(e) then
        add(tr("Rivalen-Profil", "Rival profile"), function() NS.Rivalry.Open(e) end)
    end
    add(tr("Verlauf anzeigen", "Show history"), function() NS.SettingsUI.Details(e.name) end)
    return out
end

function M.Open(e)
    local f = M.frame
    if not f then
        f = window("ZenialWatchPlayerMenu", WIDTH); f.buttons = {}
        M.frame = f
    end
    if M.note then M.note:Hide() end
    local entries = M.Entries(e)
    f.title:SetText(e.name)
    for i = 1, math.max(#entries, #f.buttons) do
        local b, entry = f.buttons[i], entries[i]
        if entry and not b then
            b = T.Button(f, "", WIDTH - 2 * PAD, ROW, nil, "secondary")
            b:SetPoint("TOPLEFT", PAD, -(PAD + 20 + (i - 1) * (ROW + 2)))
            f.buttons[i] = b
        end
        if entry then
            b:SetText(entry.text)
            b:SetScript("OnClick", function() f:Hide(); entry.action() end)
        end
        b:SetShown(entry ~= nil)
    end
    f:SetSize(WIDTH, PAD + 20 + #entries * (ROW + 2) + PAD - 2)
    atCursor(f)
    f:Show()
end

function M.OpenNote(e)
    local f = M.note
    if not f then
        f = window("ZenialWatchPlayerNote", NOTE_WIDTH); M.note = f
        f:SetSize(NOTE_WIDTH, 104)
        local edit = CreateFrame("EditBox", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
        edit:SetPoint("TOPLEFT", PAD, -30); edit:SetSize(NOTE_WIDTH - 2 * PAD, 28)
        edit:SetAutoFocus(false); edit:SetFontObject("GameFontHighlightSmall"); edit:SetMaxLetters(NS.Players.NOTE_LETTERS)
        T.StyleEditBox(edit)
        f.edit = edit
        local function save()
            local target, text = f.enemy, edit:GetText()
            f:Hide()
            NS.Players.SetNote(target.name, text, target.class)
        end
        f.save = T.Button(f, tr("Speichern", "Save"), 110, 26, save, "primary")
        f.save:SetPoint("BOTTOMRIGHT", -PAD, PAD)
        f.cancel = T.Button(f, tr("Abbrechen", "Cancel"), 110, 26, function() f:Hide() end, "secondary")
        f.cancel:SetPoint("RIGHT", f.save, "LEFT", -6, 0)
        edit:SetScript("OnEnterPressed", save)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        f:SetScript("OnHide", function() edit:ClearFocus() end)
    end
    f.enemy = e
    f.title:SetText(tr("Notiz zu ", "Note about ") .. e.name)
    f.edit:SetText(NS.Players.Note(e.name) or "")
    atCursor(f)
    f:Show(); f.edit:SetFocus()
end
