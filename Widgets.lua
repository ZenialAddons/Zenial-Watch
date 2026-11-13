local _,NS=...
local T,tr=NS.Theme,NS.Text
local W={}; NS.Widgets=W
-- GameTooltip hint for icon-only buttons. `de`/`en` pick the text at hover time.
function W.Tip(control,de,en)
    control.tip=tr(de,en)
    control:HookScript("OnEnter",function(self)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetText(self.tip); GameTooltip:Show()
        end
    end)
    control:HookScript("OnLeave",function() if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end end)
    return control
end
-- Native close button when the template exists on this client; otherwise the themed "×" button.
-- Both run `action`; ESC handling stays with the caller's UISpecialFrames entry.
function W.CloseButton(parent,action)
    local ok,native=pcall(CreateFrame,"Button",nil,parent,"UIPanelCloseButton")
    local close
    if ok and type(native)=="table" and native.SetPoint and native.SetScript then
        close=native; close.zenialNative=true; close:SetPoint("TOPRIGHT",-6,-6); close:SetScript("OnClick",action)
    else
        close=T.Button(parent,"×",28,26,action); close:SetPoint("TOPRIGHT",-16,-14)
    end
    return W.Tip(close,"Schließen","Close")
end
-- Cursor position in UIParent units, or nil when the client does not report one.
local function cursor()
    if type(GetCursorPosition)~="function" then return nil end
    local x,y=GetCursorPosition(); local scale=UIParent:GetEffectiveScale()
    if type(x)~="number" or type(y)~="number" or type(scale)~="number" or scale<=0 then return nil end
    return x/scale,y/scale
end
-- Corner grip for resizing by hand. `begin()` may return false to refuse; `drag(dx,dy)` receives the cursor
-- movement since the press in UIParent units, dy growing downwards; `finish()` runs once on release.
-- Begin/Drag/End are also fields, so the three steps can be driven without a mouse.
function W.SizeGrip(parent,begin,drag,finish)
    local grip=CreateFrame("Button",nil,parent); grip:SetSize(14,14); grip:SetPoint("BOTTOMRIGHT",-2,2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip.Drag=drag
    function grip.End()
        if not grip.active then return end
        grip.active=false; grip:SetScript("OnUpdate",nil); finish()
    end
    function grip.Begin()
        if grip.active or begin()==false then return end
        grip.active=true; grip.startX,grip.startY=cursor()
        grip:SetScript("OnUpdate",function()
            local x,y=cursor()
            if x and grip.startX then drag(x-grip.startX,grip.startY-y) end
            -- A release outside the grip does not always reach OnMouseUp.
            if type(IsMouseButtonDown)=="function" and not IsMouseButtonDown("LeftButton") then grip.End() end
        end)
    end
    grip:SetScript("OnMouseDown",function(_,button) if button=="LeftButton" then grip.Begin() end end)
    grip:SetScript("OnMouseUp",function() grip.End() end)
    grip:SetScript("OnHide",function() grip.End() end)
    return grip
end
